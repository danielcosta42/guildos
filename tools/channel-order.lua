-- Our channels join after the game's own (issue #494), run against the real Core/Core.lua and Core/Compat.lua.
--
-- The game gives a joined channel the lowest free number, and GuildOS's channels (the alliance's, the family's, the
-- gossip's, the mesh directory's) used to join at login before General and Trade: players found them on /1 and /2.
-- A stubbed client here numbers channels as the game does, joins its zone channels on its own schedule, and says
-- when. Checked: at login ours join only after General and Trade (or the wait's end where a zone has none); a repair
-- moves ours off a low number and puts them back in the same chat windows; a player's own channel is never touched;
-- nothing joins or leaves in combat; a /reload does not join twice; and no module joins a channel any other way.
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
local frames, timers, clock, slots, log, combat, windows

local function fire(event, ...)
  for _, f in ipairs(frames) do
    if f.events[event] and f.fn then f.fn(f, event, ...) end
  end
end

local seq = 0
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

-- The game's join: the lowest free number, a moment later (the server answers), and the channel shows in the
-- first chat window, as the client does with a channel joined by name.
local function clientJoin(name, password, byAddon)
  if byAddon then
    log[#log + 1] = { what = "join", name = name, password = password, at = clock, combat = combat }
  end
  after(0.2, function()
    if numberOf(name) > 0 then return end
    for n = 1, 10 do
      if not slots[n] then
        slots[n] = { name = name, password = password }
        windows[1][name:lower()] = name
        fire("CHAT_MSG_CHANNEL_NOTICE", "YOU_JOINED", "", "", n .. ". " .. name, "", "", 0, n, name)
        fire("CHANNEL_UI_UPDATE")
        return
      end
    end
  end)
end

local function clientLeave(name, byAddon)
  if byAddon then log[#log + 1] = { what = "leave", name = name, at = clock, combat = combat } end
  local n = numberOf(name)
  if n == 0 then return end
  slots[n] = nil
  fire("CHAT_MSG_CHANNEL_NOTICE", "YOU_LEFT", "", "", n .. ". " .. name, "", "", 0, n, name)
  fire("CHANNEL_UI_UPDATE")
end

local function load()
  frames, timers, clock, slots, log, combat = {}, {}, 100, {}, {}, false
  windows = { {}, {}, {} }
  DEFAULT_CHAT_FRAME = { AddMessage = function() end }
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
  function JoinChannelByName(name) clientJoin(name, nil, true) end
  function JoinTemporaryChannel(name, password) clientJoin(name, password, true) end
  function LeaveChannelByName(name) clientLeave(name, true) end
  function GetChannelList()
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
  NUM_CHAT_WINDOWS = 3
  for i = 1, 3 do _G["ChatFrame" .. i] = { id = i } end
  function GetChatWindowChannels(i)
    local out = {}
    for _, name in pairs(windows[i]) do
      out[#out + 1] = name
      out[#out + 1] = 0
    end
    return unpack(out)
  end
  function ChatFrame_RemoveChannel(frame, name) windows[frame.id][name:lower()] = nil end
  function ChatFrame_AddChannel(frame, name) windows[frame.id][name:lower()] = name end
  GuildOSDB = {}
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  function GuildOS:Print() end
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

-- The game's own zone channels: joined by the client on its own, at the lowest free number.
local function gameJoins(at, names)
  after(at - clock, function()
    for _, name in ipairs(names) do clientJoin(name, nil, false) end
  end)
end

local function joinsOf(name)
  local n = 0
  for _, e in ipairs(log) do if e.what == "join" and e.name == name then n = n + 1 end end
  return n
end
local function leavesOf(name)
  local n = 0
  for _, e in ipairs(log) do if e.what == "leave" and e.name == name then n = n + 1 end end
  return n
end
local function firstJoinAt(name)
  for _, e in ipairs(log) do if e.what == "join" and e.name == name then return e.at end end
  return nil
end

local ALLY, ALLY_KEY = "GOSATAGabc123", "s3cr3t"
local FAM, FAM_PW = "GOSFabcdef123456", "famPassword"
local GOSSIP = "GuildOSNet"

-- The modules as they register (AllianceLink, Family, ChehulGossip) and ask (their EnsureJoined, the beacon).
local function registerOurs(G)
  G:RegisterOwnChannel(function() return ALLY, ALLY_KEY end)
  G:RegisterOwnChannel(function() return FAM, FAM_PW end)
  G:RegisterOwnChannel(function() return GOSSIP, nil, true end)
end
local function modulesAsk(G)
  G:JoinChannelLate(ALLY, ALLY_KEY, { owner = "alliance", own = true })
  G:JoinChannelLate(FAM, FAM_PW, { owner = "family", own = true })
  G:JoinChannelLate(GOSSIP, nil, { owner = "gossip", permanent = true, own = true })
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
  local went, held = G:JoinChannelLate(ALLY, ALLY_KEY, { owner = "alliance" })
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
  check(numberOf(ALLY) > 3 and numberOf(FAM) > 3 and numberOf(GOSSIP) > 3, "ours come after the game's channels")
  check(joinsOf(ALLY) == 1 and joinsOf(FAM) == 1 and joinsOf(GOSSIP) == 1, "each of ours joins exactly once")
  for _, e in ipairs(log) do
    if e.name == ALLY then check(e.password == ALLY_KEY, "the alliance's password is the same") end
    if e.name == FAM then check(e.password == FAM_PW, "the family's password is the same") end
    check(e.what == "join", "a clean login leaves nothing")
  end
  check(G:ChannelGateState().open and G:ChannelGateState().repaired, "the gate is open and looked once")
  -- Open now: a join goes at once, and one of ours joined already is not joined again.
  local w2 = G:JoinChannelLate(ALLY, ALLY_KEY, { owner = "alliance" })
  check(w2 and joinsOf(ALLY) == 1, "an open gate does not join a channel already joined")
end

-- ── 2. A zone with no Trade, and a login in an instance (no zone channel at all) ──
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
  check(firstJoinAt(ALLY) < 100 + G.CHANNEL_WAIT, "a zone without Trade does not wait for the whole timeout")
end
do
  local G = load()
  registerOurs(G)
  G:ArmChannelGate()
  local start = clock
  fire("PLAYER_ENTERING_WORLD", true, false)
  modulesAsk(G)
  advance(clock + G.CHANNEL_WAIT - 1)
  check(#log == 0, "in an instance, ours wait for the timeout")
  advance(clock + 5)
  check(joinsOf(ALLY) == 1 and firstJoinAt(ALLY) >= start + G.CHANNEL_WAIT, "after the timeout ours join")
  check(not G:ChannelGateState().repaired, "the repair waits for the zone's channels")
  -- Out of the instance: the zone's channels come after ours, and ours move out of their way once.
  gameJoins(clock + 1, { "General - Elwynn Forest", "LocalDefense - Elwynn Forest" })
  advance(clock + 3)
  -- the client of this stub fills numbers from 1: what the zone channels took is behind ours
  check(numberOf("General - Elwynn Forest") > numberOf(ALLY), "the zone's channels came after ours")
  -- the game gives General its number again on the next zone change, which the repair waits for
  after(1, function()
    clientLeave("General - Elwynn Forest", false)
    clientLeave("LocalDefense - Elwynn Forest", false)
    clientJoin("General - Elwynn Forest", nil, false)
    clientJoin("LocalDefense - Elwynn Forest", nil, false)
  end)
  advance(clock + 40)
  check(numberOf("General - Elwynn Forest") == 1 and numberOf("LocalDefense - Elwynn Forest") == 2,
    "after an instance login the repair hands /1 and /2 back")
  check(numberOf(ALLY) > 2 and numberOf(FAM) > 2 and numberOf(GOSSIP) > 2, "ours sit after them")
  check(G:ChannelGateState().repaired, "the repair ran")
end

-- ── 3. Repair: an earlier session left ours on /1 and /2 ─────────────────
local function staleLogin(o)
  o = o or {}
  local G = load()
  registerOurs(G)
  -- The client brings back what it had: ours on 1 and 2 (the gossip's in the second chat window), then its own.
  slots[1] = { name = ALLY, password = ALLY_KEY }
  slots[2] = { name = GOSSIP }
  slots[3] = { name = "General - Stormwind City" }
  slots[4] = { name = "Trade - City" }
  if o.player then slots[5] = { name = o.player } end
  windows[2][GOSSIP:lower()] = GOSSIP
  windows[1]["general - stormwind city"] = "General - Stormwind City"
  combat = o.combat or false
  G:ArmChannelGate()
  fire("PLAYER_ENTERING_WORLD", true, false)
  return G
end
do
  local G = staleLogin()
  advance(clock + 3)
  check(leavesOf(ALLY) == 1 and leavesOf(GOSSIP) == 1, "the repair leaves ours on a low number")
  check(joinsOf(ALLY) == 0, "and does not join them again at once")
  -- The game hands its channels their numbers back (a zone change).
  after(1, function()
    clientLeave("General - Stormwind City", false)
    clientLeave("Trade - City", false)
    clientJoin("General - Stormwind City", nil, false)
    clientJoin("Trade - City", nil, false)
  end)
  advance(clock + 3)
  check(numberOf("General - Stormwind City") == 1 and numberOf("Trade - City") == 2, "General and Trade are /1 and /2")
  advance(clock + 30)
  check(numberOf(ALLY) > 2 and numberOf(GOSSIP) > 2, "ours join again after them")
  check(joinsOf(ALLY) == 1 and joinsOf(GOSSIP) == 1, "each joins again once")
  for _, e in ipairs(log) do
    if e.what == "join" and e.name == ALLY then check(e.password == ALLY_KEY, "the rejoin keeps the password") end
  end
  check(windows[2][GOSSIP:lower()] ~= nil, "the gossip's channel is back in the window it was in")
  check(windows[1][GOSSIP:lower()] == nil, "and not added to a window it was not in")
  check(windows[1][ALLY:lower()] == nil, "a hidden channel stays out of the chat windows")
  -- Once a session: another zone's channel list does not move ours again.
  local before = #log
  fire("PLAYER_ENTERING_WORLD", false, false)
  fire("CHANNEL_UI_UPDATE")
  advance(clock + 60)
  check(#log == before, "the repair runs at most once a session")
end
do
  -- The game never gives the numbers back: ours join again at the wait's end, not never.
  local G = staleLogin()
  advance(clock + G.CHANNEL_REPAIR_WAIT - 2)
  check(joinsOf(ALLY) == 0, "the repair waits for the game's channels")
  advance(clock + 10)
  check(joinsOf(ALLY) == 1 and joinsOf(GOSSIP) == 1, "after the wait ours join again anyway")
  check(windows[2][GOSSIP:lower()] ~= nil and windows[1][GOSSIP:lower()] == nil, "the chat windows are as they were")
end

-- ── 4. A player's own channel is never touched ──────────────────────────
do
  local G = load()
  registerOurs(G)
  slots[1] = { name = "MyRaidChat" }
  slots[2] = { name = "GOSAlliance" }       -- a player's channel that only looks like ours
  slots[3] = { name = "General - Stormwind City" }
  slots[4] = { name = "Trade - City" }
  slots[5] = { name = FAM, password = FAM_PW }
  G:ArmChannelGate()
  fire("PLAYER_ENTERING_WORLD", true, false)
  advance(clock + 40)
  check(leavesOf("MyRaidChat") == 0 and leavesOf("GOSAlliance") == 0, "a player's channels are never left")
  check(joinsOf("MyRaidChat") == 0 and joinsOf("GOSAlliance") == 0, "nor joined")
  check(leavesOf(FAM) == 0, "ours after the game's channels stay where they are")
  check(numberOf("MyRaidChat") == 1 and numberOf("GOSAlliance") == 2, "the player's numbers stay")
  local plan = G.ChannelRepairPlan({ { num = 1, name = "MyRaidChat" }, { num = 2, name = "General - X" } }, G:OwnChannels())
  check(#plan == 0, "the plan never names a channel that is not ours")
end
do
  -- Ours on /1 with a player's channel on /2: ours move, the player's stays.
  local G = staleLogin({ player = "Lotus" })
  advance(clock + 40)
  check(leavesOf("Lotus") == 0 and numberOf("Lotus") == 5, "the player's channel is left alone in a repair")
end

-- ── 5. Combat: nothing joins or leaves ─────────────────────────────────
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
end
do
  local G = staleLogin({ combat = true })
  advance(clock + 30)
  check(#log == 0, "a repair does not leave in combat")
  combat = false
  fire("PLAYER_REGEN_ENABLED")
  advance(clock + 1)
  check(leavesOf(ALLY) == 1, "the repair runs when the fight is over")
  combat = true                              -- a fight starts while the repair waits
  advance(clock + 60)
  check(joinsOf(ALLY) == 0, "nothing joins again in combat")
  for _, e in ipairs(log) do check(not e.combat, "no join or leave happened in combat") end
  combat = false
  fire("PLAYER_REGEN_ENABLED")
  advance(clock + 5)
  check(joinsOf(ALLY) == 1 and joinsOf(GOSSIP) == 1, "ours join again after the fight")
  for _, e in ipairs(log) do check(not e.combat, "no join or leave happened in combat") end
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
  check(joinsOf(ALLY) == 0 and joinsOf(FAM) == 0, "a /reload joins nothing already joined")
  check(joinsOf(GOSSIP) == 1, "and joins once what was not")
  check(#log == 1, "and leaves nothing")
  check(numberOf(ALLY) == 3 and numberOf(FAM) == 4, "the numbers stay")
end

-- ── 7. A probe's held join that is called off never comes ────────────────
do
  local G = load()
  G:ArmChannelGate()
  G:JoinChannelLate("GOSProbe1234", nil, { owner = "probe", permanent = true })
  G:CancelChannelJoin("GOSProbe1234")
  fire("PLAYER_ENTERING_WORLD", true, false)
  gameJoins(clock + 1, { "General - Stormwind City" })
  advance(clock + 30)
  check(joinsOf("GOSProbe1234") == 0, "a cancelled join never goes")
end

-- ── 7b. A module's held join it no longer has (the alliance ended meanwhile) is let go; a renamed one replaces it ──
do
  local G = load()
  local allyName = ALLY
  G:RegisterOwnChannel(function() return allyName, ALLY_KEY end)
  G:ArmChannelGate()
  G:JoinChannelLate(FAM, FAM_PW, { owner = "family", own = true })     -- nothing registers the family here
  G:JoinChannelLate(ALLY, ALLY_KEY, { owner = "alliance", own = true })
  allyName = "GOSATAGzzz999"                                          -- a new key, a new name
  G:JoinChannelLate(allyName, ALLY_KEY, { owner = "alliance", own = true })
  fire("PLAYER_ENTERING_WORLD", true, false)
  gameJoins(clock + 1, { "General - Stormwind City" })
  advance(clock + 30)
  check(joinsOf(FAM) == 0, "a held join of a channel no module has any more never goes")
  check(joinsOf(ALLY) == 0 and joinsOf(allyName) == 1, "the owner's later ask replaced the held one")
end

-- ── 8. Compat: the zone channels ─────────────────────────────────────────
do
  local G = load()
  local C = G.Compat
  check(C.IsZoneChannel("General - Stormwind City") and C.IsZoneChannel("Trade - City")
    and C.IsZoneChannel("Trade (Services) - City") and C.IsZoneChannel("Général - Forêt d'Elwynn")
    and C.IsZoneChannel("General"), "the game's zone channels are known in any language")
  check(not C.IsZoneChannel(ALLY) and not C.IsZoneChannel("ChehulNetA") and not C.IsZoneChannel("MyRaidChat")
    and not C.IsZoneChannel("LookingForGroup"), "a created channel is not a zone channel")
end

-- ── 9. Every join of ours goes through GuildOS:JoinChannelLate ────────────
do
  local scanned = 0
  local function scan(path)
    local f = io.open(ADDON .. "/" .. path)
    if not f then return end
    local n = 0
    for line in f:lines() do
      n = n + 1
      local code = line:gsub("%-%-.*$", "")
      local bad = code:find("Compat%.JoinPrivateChannel%s*%(") or code:find("Compat%.JoinChannel%s*%(")
        or code:find("[^%w_%.]JoinTemporaryChannel%s*%(") or code:find("[^%w_%.]JoinChannelByName%s*%(")
        or code:find("[^%w_%.]JoinPermanentChannel%s*%(")
        or code:find("Compat%.JoinChannel%s*,") or code:find("Compat%.JoinPrivateChannel%s*,")
      if bad then check(false, path .. ":" .. n .. " joins a channel outside GuildOS:JoinChannelLate") end
    end
    f:close()
    scanned = scanned + 1
  end
  local toc = io.open(ADDON .. "/GuildOS.toc")
  check(toc ~= nil, "the TOC is there")
  for line in toc:lines() do
    local path = line:gsub("\r", ""):gsub("\\", "/")
    if path:match("%.lua$") and not path:match("^Libs/") and path ~= "Core/Compat.lua"
      and path ~= "Core/Core.lua" and path ~= "Modules/ChehulNet.lua" then
      scan(path)
    end
  end
  toc:close()
  check(scanned > 100, "every file the TOC loads was read")
end

print(string.format("channel-order: %d checks passed", checks))
