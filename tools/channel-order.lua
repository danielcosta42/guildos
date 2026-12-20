-- Our channels join after the game's own (issue #494), run against the real Core/Core.lua, Core/Compat.lua and
-- Core/Probe.lua.
--
-- The game gives a joined channel the lowest free number and never numbers it again, and GuildOS's channels (the
-- alliance's, the family's) used to join at login before General and Trade: players found them on /1 and /2. A stubbed
-- client here numbers channels as the game does (a left channel's number stays empty, nothing moves down), joins its
-- own channels on its own schedule, and says when. Checked: at login ours join only after General and Trade, or the
-- wait's end where a place has none; nothing of ours is ever left to move it; a held join goes only while its owner
-- still claims the channel, and a cancel calls it off; nothing joins in combat; a /reload does not join twice; the
-- gate stops reading the channel list once open; the probe says "held"; and no file joins a channel any other way.
--
--   luajit -e 'ADDON="."' tools/channel-order.lua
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

-- ── The stubbed client ──────────────────────────────────────────────────
local frames, timers, clock, slots, log, combat, printed, listReads, seq

local function fire(event, ...)
  for _, f in ipairs(frames) do
    if f.events[event] and f.fn then f.fn(f, event, ...) end
  end
end

local function after(delay, fn)
  seq = seq + 1
  timers[#timers + 1] = { at = clock + delay, fn = fn, seq = seq }
end

local function numberOf(name)
  for n = 1, 10 do
    if slots[n] and slots[n].name:lower() == name:lower() then return n end
  end
  return 0
end

-- The game's join: the lowest free number, a moment later (the server answers). Numbers are given once: a channel
-- keeps its number until it is left, and a number given up stays empty until the next join takes it.
local function clientJoin(name, password, byAddon, permanent)
  if byAddon then
    log[#log + 1] = { what = "join", name = name, password = password, at = clock, combat = combat,
                      permanent = permanent }
  end
  after(0.2, function()
    if numberOf(name) > 0 then return end
    for n = 1, 10 do
      if not slots[n] then
        slots[n] = { name = name, password = password }
        fire("CHAT_MSG_CHANNEL_NOTICE", "YOU_JOINED", "", "", n .. ". " .. name, "", "", 0, n, name)
        fire("CHANNEL_UI_UPDATE")
        return
      end
    end
  end)
end

local function load()
  frames, timers, clock, slots, log, combat, printed, listReads, seq = {}, {}, 100, {}, {}, false, {}, 0, 0
  DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) printed[#printed + 1] = tostring(msg) end }
  function CreateFrame()
    local f = { events = {} }
    function f:RegisterEvent(e) self.events[e] = true end
    function f:UnregisterEvent(e) self.events[e] = nil end
    function f:SetScript(_, fn) self.fn = fn end
    frames[#frames + 1] = f
    return f
  end
  function hooksecurefunc() end
  function GetTime() return clock end
  function GetServerTime() return 1759500000 + math.floor(clock) end
  C_Timer = { After = after }
  function issecretvalue() return false end
  function GetBuildInfo() return "1.15.7", "60000", "", 11507 end
  WOW_PROJECT_ID, WOW_PROJECT_CLASSIC = 2, 2
  function InCombatLockdown() return combat end
  function IsInGuild() return true end
  function GetRealmName() return "Realm" end
  function UnitName() return "Tester" end
  function JoinChannelByName(name) clientJoin(name, nil, true, true) end
  function JoinTemporaryChannel(name, password) clientJoin(name, password, true) end
  function LeaveChannelByName(name)
    log[#log + 1] = { what = "leave", name = name, at = clock, combat = combat }
    local n = numberOf(name)
    if n > 0 then slots[n] = nil end
  end
  function GetChannelList()
    listReads = listReads + 1
    local out = {}
    for n = 1, 10 do
      if slots[n] then
        out[#out + 1] = n
        out[#out + 1] = slots[n].name
        out[#out + 1] = false
      end
    end
    return unpack(out)
  end
  function GetChannelName(id)
    if type(id) == "number" then
      return slots[id] and id or 0, slots[id] and slots[id].name or nil
    end
    local n = numberOf(id)
    return n, n > 0 and slots[n].name or nil
  end
  EnumerateServerChannels, C_ChatInfo, Enum = nil, nil, nil
  GuildOSDB = {}
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  return GuildOS
end

local function advance(untilT)
  while true do
    table.sort(timers, function(a, b) return a.at < b.at or (a.at == b.at and a.seq < b.seq) end)
    local t = timers[1]
    if not t or t.at > untilT then break end
    table.remove(timers, 1)
    clock = t.at
    t.fn()
  end
  clock = untilT
end

-- The game's own channels: joined by the client on its own, at the lowest free number.
local function gameJoins(at, names)
  after(at - clock, function()
    for _, name in ipairs(names) do clientJoin(name, nil, false) end
  end)
end

local function count(what, name)
  local n = 0
  for _, e in ipairs(log) do if e.what == what and e.name == name then n = n + 1 end end
  return n
end
local function joinsOf(name) return count("join", name) end
local function leaves()
  local n = 0
  for _, e in ipairs(log) do if e.what == "leave" then n = n + 1 end end
  return n
end
local function firstJoin(name)
  for _, e in ipairs(log) do if e.what == "join" and e.name == name then return e end end
  return nil
end
local function said(text)
  for _, line in ipairs(printed) do if line:find(text, 1, true) then return true end end
  return false
end

local ALLY, ALLY_KEY = "GOSATAGabc123", "s3cr3t"
local FAM, FAM_PW = "GOSFabcdef123456", "famPassword"

-- The modules as they register (AllianceLink, Family) and ask (their EnsureJoined).
local claims
local function registerOurs(G)
  claims = { [ALLY] = ALLY_KEY, [FAM] = FAM_PW }
  G:RegisterOwnChannel(function() if claims[ALLY] then return ALLY, claims[ALLY] end end)
  G:RegisterOwnChannel(function() if claims[FAM] then return FAM, claims[FAM] end end)
end
local function modulesAsk(G)
  G:JoinChannelLate(ALLY, ALLY_KEY, { owner = "alliance", own = true })
  G:JoinChannelLate(FAM, FAM_PW, { owner = "family", own = true })
end

-- ── 0. No gate armed (a test that never loads the addon): a join goes at once ──
do
  local G = load()
  local went, held = G:JoinChannelLate(ALLY, ALLY_KEY)
  check(went and not held and joinsOf(ALLY) == 1, "without ADDON_LOADED a join goes at once, as before")
end

-- ── 1. Login in a city: ours join only after General and Trade ───────────
do
  local G = load()
  registerOurs(G)
  G:ArmChannelGate()                       -- ADDON_LOADED
  modulesAsk(G)                            -- PLAYER_LOGIN: the modules start and ask at once
  local went, held = G:JoinChannelLate(ALLY, ALLY_KEY, { owner = "alliance", own = true })
  check(not went and held, "a join asked before the world is held")
  fire("PLAYER_ENTERING_WORLD", true, false)
  advance(clock + 3)
  modulesAsk(G)                            -- the watchdogs ask again: still one each
  check(#log == 0, "nothing of ours joins before the game's channels are in")
  gameJoins(clock + 1, { "General - Stormwind City", "Trade - City", "LocalDefense - Stormwind City" })
  advance(clock + 20)
  check(numberOf("General - Stormwind City") == 1, "General keeps /1")
  check(numberOf("Trade - City") == 2, "Trade keeps /2")
  check(numberOf("LocalDefense - Stormwind City") == 3, "LocalDefense keeps /3")
  check(numberOf(ALLY) > 3 and numberOf(FAM) > 3, "ours come after the game's channels")
  check(joinsOf(ALLY) == 1 and joinsOf(FAM) == 1, "each of ours joins exactly once")
  check(firstJoin(ALLY).password == ALLY_KEY and firstJoin(FAM).password == FAM_PW, "the passwords are the same")
  check(leaves() == 0, "a login leaves nothing")
  check(G:ChannelGateState().open, "the gate is open")
  -- Open now: a join goes at once, and one of ours joined already is not joined again.
  local w2 = G:JoinChannelLate(ALLY, ALLY_KEY, { owner = "alliance", own = true })
  check(w2 and joinsOf(ALLY) == 1, "an open gate does not join a channel already joined")
  -- Open: the channel list is not read on every change any more.
  local reads = listReads
  for _ = 1, 20 do fire("CHANNEL_UI_UPDATE"); fire("CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED") end
  check(listReads == reads, "once open, the gate stops reading the channel list")
end

-- ── 2. A zone with no Trade; the game's channels in another language ─────
do
  local G = load()
  registerOurs(G)
  G:ArmChannelGate()
  modulesAsk(G)
  fire("PLAYER_ENTERING_WORLD", true, false)
  gameJoins(clock + 2, { "General - Elwynn Forest", "LocalDefense - Elwynn Forest" })
  advance(clock + 20)
  check(numberOf("General - Elwynn Forest") == 1 and numberOf("LocalDefense - Elwynn Forest") == 2,
    "with no Trade, General and LocalDefense keep /1 and /2")
  check(numberOf(ALLY) >= 3 and numberOf(FAM) >= 3, "ours come after them")
  check(firstJoin(ALLY).at < 100 + G.CHANNEL_WAIT, "a zone without Trade does not wait for the whole timeout")
end
do
  local G = load()
  registerOurs(G)
  G:ArmChannelGate()
  modulesAsk(G)
  fire("PLAYER_ENTERING_WORLD", true, false)
  gameJoins(clock + 2, { "Общий: Элвиннский лес", "Торговля: Город" })
  advance(clock + 20)
  check(numberOf("Общий: Элвиннский лес") == 1 and numberOf("Торговля: Город") == 2, "ruRU's channels keep /1 and /2")
  check(firstJoin(ALLY).at < 100 + G.CHANNEL_WAIT, "and are known as the game's without the timeout")
end

-- ── 3. An instance login: no channel of the game's, ours join at the deadline and stay ──
do
  local G = load()
  registerOurs(G)
  G:ArmChannelGate()
  local start = clock
  fire("PLAYER_ENTERING_WORLD", true, false)
  modulesAsk(G)
  advance(clock + G.CHANNEL_WAIT - 1)
  check(#log == 0, "in an instance, ours wait for the deadline")
  advance(clock + 5)
  check(joinsOf(ALLY) == 1 and joinsOf(FAM) == 1 and firstJoin(ALLY).at >= start + G.CHANNEL_WAIT,
    "at the deadline ours join: the family's chat works in a dungeon")
  -- Out of the instance the game's channels come after ours; nothing of ours is left to make room.
  gameJoins(clock + 5, { "General - Elwynn Forest", "LocalDefense - Elwynn Forest" })
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(clock + 60)
  check(leaves() == 0, "no channel of ours is ever left to move it")
  check(joinsOf(ALLY) == 1 and joinsOf(FAM) == 1, "nor joined again")
end

-- ── 4. A player's own channels are never touched ────────────────────────
do
  local G = load()
  registerOurs(G)
  slots[1] = { name = ALLY, password = ALLY_KEY }   -- an earlier session's: it stays where it is
  slots[2] = { name = "MyRaidChat" }
  slots[3] = { name = "General - Stormwind City" }
  slots[4] = { name = "Trade - City" }
  G:ArmChannelGate()
  modulesAsk(G)
  fire("PLAYER_ENTERING_WORLD", true, false)
  advance(clock + 60)
  check(leaves() == 0, "nothing is left at login, ours or the player's")
  check(joinsOf("MyRaidChat") == 0 and numberOf("MyRaidChat") == 2, "the player's channel is untouched")
  check(joinsOf(ALLY) == 0 and numberOf(ALLY) == 1, "ours already in is not joined again")
  check(joinsOf(FAM) == 1 and numberOf(FAM) == 5, "ours not in joins after the game's")
end

-- ── 5. Combat: nothing joins ────────────────────────────────────────────
do
  local G = load()
  registerOurs(G)
  G:ArmChannelGate()
  combat = true
  modulesAsk(G)
  fire("PLAYER_ENTERING_WORLD", true, false)
  gameJoins(clock + 1, { "General - Stormwind City", "Trade - City" })
  advance(clock + 30)
  check(#log == 0, "nothing of ours joins in combat")
  combat = false
  fire("PLAYER_REGEN_ENABLED")
  advance(clock + 5)
  check(joinsOf(ALLY) == 1 and numberOf(ALLY) == 3, "ours join once the fight is over, after the game's")
  -- A fight after the gate opened: a join asked in it waits for its end.
  combat = true
  local went, held = G:JoinChannelLate(ALLY .. "x", nil, { owner = "probe" })
  check(not went and held, "a join asked in combat is held")
  advance(clock + 10)
  combat = false
  fire("PLAYER_REGEN_ENABLED")
  advance(clock + 1)
  check(joinsOf(ALLY .. "x") == 1, "and goes when the fight ends")
  for _, e in ipairs(log) do check(not e.combat, "no join happened in combat") end
end

-- ── 6. A /reload: ours are still in, and nothing joins twice ─────────────
do
  local G = load()
  registerOurs(G)
  slots[1] = { name = "General - Stormwind City" }
  slots[2] = { name = "Trade - City" }
  slots[3] = { name = ALLY, password = ALLY_KEY }
  slots[4] = { name = FAM, password = FAM_PW }
  G:ArmChannelGate()
  modulesAsk(G)
  fire("PLAYER_ENTERING_WORLD", false, true)
  advance(clock + 3)
  modulesAsk(G)
  advance(clock + 30)
  check(#log == 0, "a /reload joins and leaves nothing")
  check(numberOf(ALLY) == 3 and numberOf(FAM) == 4, "the numbers stay")
end

-- ── 7. A held join goes only while its owner still wants it ──────────────
do
  local G = load()
  registerOurs(G)
  G:ArmChannelGate()
  modulesAsk(G)
  G:JoinChannelLate("GOSProbe1234", nil, { owner = "probe", permanent = true })
  G:JoinChannelLate("GOSInv5555", nil, { owner = "probe2", permanent = true })
  G:CancelChannelJoin("GOSProbe1234")                -- by name
  G:CancelChannelJoin(nil, "probe2")                 -- by owner
  claims[FAM] = nil                                  -- the family ended while the join waited
  claims[ALLY] = "newKey"                            -- the alliance's key changed: same name here, new password
  local newFam = "GOSFzzzzzz999999"
  claims[newFam] = "newFamPw"
  G:RegisterOwnChannel(function() if claims[newFam] then return newFam, claims[newFam] end end)
  G:JoinChannelLate(newFam, "newFamPw", { owner = "family", own = true })   -- replaces the held old one
  check(G:ChannelGateState().held == 2, "a later ask of an owner replaces its held one")
  fire("PLAYER_ENTERING_WORLD", true, false)
  gameJoins(clock + 1, { "General - Stormwind City" })
  advance(clock + 30)
  check(joinsOf("GOSProbe1234") == 0 and joinsOf("GOSInv5555") == 0, "a cancelled join never goes")
  check(joinsOf(FAM) == 0, "a held join of a channel no module claims any more never goes")
  check(joinsOf(newFam) == 1, "the owner's later ask goes")
  check(joinsOf(ALLY) == 1 and firstJoin(ALLY).password == "newKey", "a held join goes with the password claimed now")
  -- Open, an ask for a channel nobody claims does not go either.
  local went = G:JoinChannelLate("GOSAOLDabc999", "k", { owner = "alliance", own = true })
  check(not went and joinsOf("GOSAOLDabc999") == 0, "an open gate does not join a channel no module claims")
end

-- ── 8. Compat: the game's channels in any language ───────────────────────
do
  local G = load()
  local C = G.Compat
  check(C.IsZoneChannel("General - Stormwind City") and C.IsZoneChannel("Trade - City")
    and C.IsZoneChannel("Trade (Services) - City") and C.IsZoneChannel("Général - Forêt d'Elwynn")
    and C.IsZoneChannel("Общий: Элвиннский лес") and C.IsZoneChannel("General"), "the game's channels are known")
  check(not C.IsZoneChannel(ALLY) and not C.IsZoneChannel(FAM) and not C.IsZoneChannel("MyRaidChat")
    and not C.IsZoneChannel("LookingForGroup") and not C.IsZoneChannel(""), "a created channel is not one of them")
  EnumerateServerChannels = function() return "Allgemein", "Handel", "LokaleVerteidigung" end
  check(C.IsZoneChannel("Allgemein") and C.IsZoneChannel("Handel (Dienste)")
    and C.IsZoneChannel("LokaleVerteidigung-Wald"), "a name the server lists counts, whatever follows it")
  check(not C.IsZoneChannel("Allgemeinplatz"), "but not a longer word that starts with it")
  EnumerateServerChannels = nil
  Enum = { PermanentChatChannelType = { None = 0, Zone = 1, Communities = 2, Custom = 3 } }
  C_ChatInfo = { GetChannelInfoFromIdentifier = function(name)
    if name == "Zonekanal" then return { channelType = 1, zoneChannelID = 0 } end
    if name == "Zonenummer" then return { channelType = 0, zoneChannelID = 22 } end
    return { channelType = 3, zoneChannelID = 0 }
  end }
  check(C.IsZoneChannel("Zonekanal") and C.IsZoneChannel("Zonenummer"), "the client's own word counts")
  check(not C.IsZoneChannel(ALLY), "a custom channel by the client's word is not one")
  C_ChatInfo, Enum = nil, nil
end

-- ── 9. The probe: a join held reports "held" ─────────────────────────────
do
  local G = load()
  C_ChatInfo = { InChatMessagingLockdown = function() return false end, RegisterAddonMessagePrefix = function() return true end,
                 SendAddonMessage = function() return 0 end }
  dofile(ADDON .. "/Core/Probe.lua")
  G.CHANNEL_WAIT = 30                                -- the probe's verdict (15 s) comes before the gate opens
  G:ArmChannelGate()
  fire("PLAYER_ENTERING_WORLD", true, false)        -- the game's channels are not in yet
  local run = G.Probe:RunChannel()
  check(run and run.clickSkipped == "held", "a probe whose join is held says held, not no number")
  check(said("The channel waits for the game's own channels"), "and tells the player to try again")
  advance(clock + 20)                                -- the verdict, before any channel of the game's
  local res = GuildOSDB.probeChannel
  check(res and res.held == true and res.clickSkipped == "held", "the saved verdict says held")
  check(said("The channel's join was held"), "the verdict says held, not could not be joined")
  check(not said("The channel could not be joined."), "and not that the channel could not be joined")
  advance(clock + 60)
  check(G:ChannelGateState().open and joinsOf(run.name) == 0, "the held join never goes after the verdict")
  C_ChatInfo = nil
end


-- ── 11. Ours to the end (#537): the game's own reorder, stubbed as the client's ──────────
-- C_ChatInfo.SwapChatChannelsByChannelIndex swaps two numbers (either may be empty), `lag` seconds later, and says
-- CHANNEL_UI_UPDATE; `noop` makes a client that takes the call and moves nothing.
local swapsSent, swapLag, swapNoop, lockdown
local function withSwap()
  swapsSent, swapLag, swapNoop, lockdown = {}, 0, false, false
  C_ChatInfo = {
    InChatMessagingLockdown = function() return lockdown end,
    SwapChatChannelsByChannelIndex = function(a, b)
      swapsSent[#swapsSent + 1] = { a, b, combat = combat, lockdown = lockdown, at = clock }
      local function apply()
        if not swapNoop then slots[a], slots[b] = slots[b], slots[a] end
        fire("CHANNEL_UI_UPDATE")
      end
      if swapLag > 0 then after(swapLag, apply) else apply() end
    end,
  }
end
local function order()
  local out = {}
  for n = 1, 10 do out[#out + 1] = slots[n] and slots[n].name or "-" end
  return table.concat(out, ","):gsub("[,%-]+$", "")
end

-- The planner, pure.
do
  local G = load()
  local function ours(n) return n:sub(1, 3) == "GOS" end
  local function plan(list)
    local l = {}
    for n, name in pairs(list) do l[#l + 1] = { num = n, name = name } end
    local out = {}
    for _, s in ipairs(G.PlanChannelOrder(l, ours)) do out[#out + 1] = s[1] .. ">" .. s[2] end
    return table.concat(out, " ")
  end
  check(plan({ "General", "Trade", "GOSF1" }) == "", "ours already last: nothing to do")
  check(plan({ "General", "GOSF1", "Trade" }) == "2>3", "a game channel after ours: one swap")
  check(plan({ "General", "GOSF1", "GOSA1", "Trade" }) == "3>4 2>3", "two of ours keep their order")
  check(plan({ [1] = "General", [2] = "GOSF1", [4] = "Trade" }) == "2>4", "an empty number between is skipped")
  check(plan({ "GOSF1", "Mine", "General" }) == "1>2 2>3", "the player's channel and the game's keep their order")
  check(plan({}) == "" and plan({ "GOSF1" }) == "", "nothing, or only ours: nothing to do")
end

-- Login outside a city, then the city: Trade and LocalDefense come after ours, and ours move to the end.
do
  local G = load()
  withSwap()
  registerOurs(G)
  G:ArmChannelGate()
  modulesAsk(G)
  fire("PLAYER_ENTERING_WORLD", true, false)
  gameJoins(clock + 1, { "General - Elwynn Forest" })
  advance(clock + 20)
  check(numberOf(ALLY) == 2 and numberOf(FAM) == 3, "outside a city ours come right after General")
  check(#swapsSent == 0, "and nothing moves while the order is right")
  gameJoins(clock + 5, { "Trade - City", "LocalDefense - Stormwind City" })
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(clock + 30)
  check(order() == "General - Elwynn Forest,Trade - City,LocalDefense - Stormwind City," .. ALLY .. "," .. FAM,
    "in the city Trade and LocalDefense get /2 and /3 back, ours after them: " .. order())
  check(leaves() == 0 and joinsOf(ALLY) == 1 and joinsOf(FAM) == 1, "moved, never left nor joined again")
  local sent = #swapsSent
  for _ = 1, 30 do fire("CHANNEL_UI_UPDATE"); fire("CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED") end
  advance(clock + 30)
  check(#swapsSent == sent, "once in order, nothing more is sent")
  C_ChatInfo = nil
end

-- A player's own channel: it keeps its number before ours, and its order with the game's.
do
  local G = load()
  withSwap()
  registerOurs(G)
  slots[1] = { name = "General - Stormwind City" }
  slots[2] = { name = "MyRaidChat" }
  G:ArmChannelGate()
  modulesAsk(G)
  fire("PLAYER_ENTERING_WORLD", true, false)
  advance(clock + 20)
  check(numberOf(ALLY) == 3 and numberOf(FAM) == 4, "ours join after the player's channel")
  gameJoins(clock + 1, { "Trade - City" })
  advance(clock + 20)
  check(numberOf("MyRaidChat") == 2, "the player's channel keeps /2")
  check(order() == "General - Stormwind City,MyRaidChat,Trade - City," .. ALLY .. "," .. FAM, "Trade before ours: " .. order())
  for _, sw in ipairs(swapsSent) do
    check(sw[1] ~= 2 and sw[2] ~= 2, "no swap touches the player's channel's number")
  end
  C_ChatInfo = nil
end

-- A client slow to answer, and one that moves nothing: a swap is never sent twice, and it stops.
do
  local G = load()
  withSwap()
  swapLag = 3                                        -- longer than the reorder's delay
  registerOurs(G)
  G:ArmChannelGate()
  modulesAsk(G)
  fire("PLAYER_ENTERING_WORLD", true, false)
  gameJoins(clock + 1, { "General - Elwynn Forest" })
  advance(clock + 20)
  gameJoins(clock + 1, { "Trade - City" })
  advance(clock + 40)
  check(numberOf("Trade - City") == 2 and numberOf(FAM) == 4, "a slow client still ends in order: " .. order())
  check(#swapsSent == 2, "each swap sent once, never undone by a second: " .. #swapsSent)
  C_ChatInfo = nil
end
do
  local G = load()
  withSwap()
  swapNoop = true
  registerOurs(G)
  G:ArmChannelGate()
  modulesAsk(G)
  fire("PLAYER_ENTERING_WORLD", true, false)
  gameJoins(clock + 1, { "General - Elwynn Forest" })
  advance(clock + 20)
  gameJoins(clock + 1, { "Trade - City" })
  advance(clock + 120)
  for _ = 1, 50 do fire("CHANNEL_UI_UPDATE") end
  advance(clock + 120)
  local once = #swapsSent
  check(once >= 1 and once <= 2, "a client that moves nothing gets the fix once: " .. once)
  for _ = 1, 20 do fire("PLAYER_ENTERING_WORLD", false, false); advance(clock + 30) end
  check(#swapsSent <= G.CHANNEL_REORDER_MAX, "and never more than the session's cap, loading screens included")
  check(leaves() == 0, "nothing is left to move it")
  C_ChatInfo = nil
end

-- Combat and the chat lockdown: nothing moves until they are over.
do
  local G = load()
  withSwap()
  registerOurs(G)
  G:ArmChannelGate()
  modulesAsk(G)
  fire("PLAYER_ENTERING_WORLD", true, false)
  gameJoins(clock + 1, { "General - Elwynn Forest" })
  advance(clock + 20)
  combat = true
  gameJoins(clock + 1, { "Trade - City" })
  advance(clock + 30)
  check(#swapsSent == 0 and numberOf(ALLY) == 2, "in combat nothing moves")
  combat = false
  fire("PLAYER_REGEN_ENABLED")
  advance(clock + 5)
  check(numberOf("Trade - City") == 2 and numberOf(FAM) == 4, "the fight over, ours move: " .. order())
  lockdown = true
  gameJoins(clock + 1, { "LocalDefense - Stormwind City" })
  advance(clock + 20)
  check(numberOf("LocalDefense - Stormwind City") == 5, "joined after ours")
  local sent = #swapsSent
  advance(clock + 10)
  check(#swapsSent == sent, "in a chat lockdown nothing moves")
  lockdown = false
  advance(clock + 10)
  check(numberOf("LocalDefense - Stormwind City") == 3 and numberOf(FAM) == 5, "the lockdown over, ours move: " .. order())
  for _, sw in ipairs(swapsSent) do check(not sw.combat and not sw.lockdown, "no swap in combat or lockdown") end
  C_ChatInfo = nil
end

-- A probe's channel a crash left saved: the game rejoins it on /1 at login, and it goes to the end until it is left.
do
  local G = load()
  withSwap()
  registerOurs(G)
  slots[1] = { name = "GOSProbe4321" }
  G:ArmChannelGate()
  fire("PLAYER_ENTERING_WORLD", true, false)
  gameJoins(clock + 1, { "General - Stormwind City", "Trade - City" })
  advance(clock + 20)
  check(numberOf("General - Stormwind City") == 1 and numberOf("Trade - City") == 2 and numberOf("GOSProbe4321") == 3,
    "the leftover probe channel moves after the game's: " .. order())
  C_ChatInfo = nil
end

-- Paced (v2.15.0 hitch: StutterAlert named GuildOS for 842 ms): ours back on /1 and /2 at login and eight of the
-- game's channels after them is a fix of 16 swaps. Each swap makes the client redraw its channel lists and fire
-- CHANNEL_UI_UPDATE to every chat addon: never two in one frame (one clock reading here), and it still ends in order.
do
  local G = load()
  withSwap()
  registerOurs(G)
  slots[1] = { name = ALLY, password = ALLY_KEY }
  slots[2] = { name = FAM, password = FAM_PW }
  G:ArmChannelGate()
  modulesAsk(G)
  fire("PLAYER_ENTERING_WORLD", true, false)
  gameJoins(clock + 1, { "General - Stormwind City", "Trade - City", "LocalDefense - Stormwind City",
    "LookingForGroup", "WorldDefense", "GuildRecruitment - City", "MyRaidChat", "MyTrades" })
  advance(clock + 120)
  check(order() == "General - Stormwind City,Trade - City,LocalDefense - Stormwind City,LookingForGroup,WorldDefense,"
    .. "GuildRecruitment - City,MyRaidChat,MyTrades," .. ALLY .. "," .. FAM, "16 swaps' worth ends in order: " .. order())
  local perFrame, most = {}, 0
  for _, sw in ipairs(swapsSent) do
    local at = sw.at
    perFrame[at] = (perFrame[at] or 0) + 1
    if perFrame[at] > most then most = perFrame[at] end
  end
  check(#swapsSent >= 8, "the fix took several swaps: " .. #swapsSent)
  check(most == 1, "never two swaps in one frame (one dispatch): " .. most)
  check(not G:ChannelReorderPending(), "and nothing left pending")
  C_ChatInfo = nil
end

-- ── 12. The probe's channel is temporary, and its automatic run waits for the order ─────────────
do
  local G = load()
  withSwap()
  C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
  C_ChatInfo.SendAddonMessage = function() return 0 end
  dofile(ADDON .. "/Core/Probe.lua")
  G:ArmChannelGate()
  fire("PLAYER_ENTERING_WORLD", true, false)
  gameJoins(clock + 1, { "General - Stormwind City" })
  advance(clock + 20)
  local run = G.Probe:RunChannel()
  advance(clock + 1)
  local j = firstJoin(run.name)
  check(j and not j.permanent, "the probe joins a temporary channel, never one the client saves")
  fire("CHANNEL_UI_UPDATE")
  check(G:ChannelReorderPending() and G.Probe:_AutoBlocked() ~= nil, "the automatic probe waits while the order is looked at")
  advance(clock + 30)
  C_ChatInfo = nil
end

-- ── 10. Every join of ours goes through GuildOS:JoinChannelLate ───────────
do
  -- Exempt: Compat (the calls) and Core.lua (the gate).
  local EXEMPT = { ["Core/Compat.lua"] = true, ["Core/Core.lua"] = true }
  local scanned = 0
  local function scan(path)
    local f = io.open(ADDON .. "/" .. path)
    if not f then return end
    local n = 0
    for line in f:lines() do
      n = n + 1
      local code = line:gsub("%-%-.*$", "")
      local bad = code:find("Compat%.JoinPrivateChannel%s*[%(,]") or code:find("Compat%.JoinChannel%s*[%(,]")
        or code:find("[^%w_%.]JoinTemporaryChannel%s*%(") or code:find("[^%w_%.]JoinChannelByName%s*%(")
        or code:find("[^%w_%.]JoinPermanentChannel%s*%(")
      if bad then check(false, path .. ":" .. n .. " joins a channel outside GuildOS:JoinChannelLate") end
    end
    f:close()
    scanned = scanned + 1
  end
  local toc = io.open(ADDON .. "/GuildOS.toc")
  check(toc ~= nil, "the TOC is there")
  for line in toc:lines() do
    local path = line:gsub("\r", ""):gsub("\\", "/")
    if path:match("%.lua$") and not path:match("^Libs/") and not EXEMPT[path] then scan(path) end
  end
  toc:close()
  check(scanned > 100, "every file the TOC loads was read")
end

print(string.format("channel-order: %d checks passed", checks))
