-- /gos probe channel (specs/071-o-recrutamento in guildos-web, Task B6), run against the real
-- Core/Core.lua, Core/Compat.lua and Core/Probe.lua.
--
-- Whether an addon message may go through a created channel, measured: the probe joins a temporary
-- channel, sends from the command (a key press) and from a timer, listens for its own echo, leaves, and
-- keeps { timer, click, heard, at } in GuildOSDB.probeChannel. The channel always ends: after a verdict,
-- after an error, after a join that never came. Nothing is ever said in a chat anybody else reads.
--
--   luajit -e 'ADDON="."' tools/probe-channel.lua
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

local frames, timers, printed, sent, clock, hardware, joined, left, filters

local function fire(event, ...)
  for _, f in ipairs(frames) do
    if f.events[event] and f.fn then f.fn(f, event, ...) end
  end
end

-- The client. `o.slowJoin`: the channel has a number only a second after the join (the game answers
-- asynchronously). `o.blockTimer`: Forever drops what a timer sends, with a result and no echo.
-- `o.joinRaises`, `o.sendRaises`: the calls themselves fail.
local function load(o)
  o = o or {}
  frames, timers, printed, sent, clock, hardware, joined, left, filters = {}, {}, {}, {}, 100, false, {}, {}, {}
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
  C_Timer = { After = function(delay, fn) timers[#timers + 1] = { at = clock + delay, fn = fn } end }
  function issecretvalue() return false end
  function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
  WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
  function SendChatMessage() error("nothing here may reach a public channel") end
  function InCombatLockdown() return o.combat or false end
  function IsInGuild() return true end
  function GetRealmName() return "Realm" end
  function ChatFrame_AddMessageEventFilter(event, fn) filters[#filters + 1] = { event = event, fn = fn } end
  function ChatFrame_RemoveMessageEventFilter(event, fn)
    for i = #filters, 1, -1 do
      if filters[i].event == event and filters[i].fn == fn then table.remove(filters, i) end
    end
  end
  Enum = { SendAddonMessageResult = { Success = 0, AddonMessageThrottle = 3 } }
  local number = 0
  function JoinChannelByName(name)
    if o.joinRaises then error("join refused") end
    number = number + 1
    joined[name] = { id = number + 4, at = clock }
  end
  function GetChannelName(name)
    local c = joined[name]
    if not c or (o.slowJoin and clock - c.at < 1) then return 0, "" end
    return c.id, name
  end
  function LeaveChannelByName(name)
    left[#left + 1] = name
    if o.leaveBlocked and not hardware and o.leaveBlocked() then return end   -- the game drops it, with no error
    joined[name] = nil
  end
  function IsEncounterInProgress() return o.encounter or false end
  GetChannelList = o.channelList and function() return unpack(o.channelList) end or nil
  C_ChatInfo = {
    InChatMessagingLockdown = function() return o.lockdown or false end,
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel, target)
      if o.sendRaises then error("send failed") end
      sent[#sent + 1] = { prefix = prefix, text = text, channel = channel, target = target, hardware = hardware }
      if channel ~= "CHANNEL" then return 0 end
      if not hardware and o.blockTimer then return 11 end   -- blocked, and nothing comes back
      timers[#timers + 1] = { at = clock + 0.1, fn = function()
        for _, c in pairs(joined) do
          if c.id == target then fire("CHAT_MSG_ADDON", prefix, o.echo and o.echo(text) or text, "CHANNEL", "Chehul-Costa") end
        end
      end }
      return 0
    end,
  }
  GuildOSDB = {}
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Core/Probe.lua")
  return GuildOS.Probe
end

local function advance(untilT)
  while true do
    table.sort(timers, function(a, b) return a.at < b.at end)
    local t = timers[1]
    if not t or t.at > untilT then break end
    table.remove(timers, 1)
    clock = t.at
    t.fn()
  end
  clock = untilT
end
local function said(text)
  for _, line in ipairs(printed) do
    if line:find(text, 1, true) then return true end
  end
  return false
end
local function listening(event)
  for _, f in ipairs(frames) do
    if f.events[event] then return true end
  end
  return false
end
local function fromCommand(Probe)
  hardware = true   -- the Enter that sent /gos probe channel
  local ok, run = pcall(Probe.RunChannel, Probe)
  hardware = false
  assert(ok, run)
  return run
end
local function stillJoined() return next(joined) ~= nil end

-- ── 1. Both attempts get through ────────────────────────────────────────
local Probe = load()
check(Probe.RunChannel, "the probe has RunChannel")
local run = fromCommand(Probe)
check(run and #sent == 1 and sent[1].channel == "CHANNEL" and sent[1].hardware and type(sent[1].target) == "number",
  "the first message goes through the channel inside the command, with the key press behind it")
check(stillJoined() and listening("CHAT_MSG_ADDON"), "the probe is in the channel and listens for its echo")
advance(clock + 3)
check(#sent == 2 and not sent[2].hardware and sent[2].channel == "CHANNEL" and sent[1].text ~= sent[2].text,
  "the second goes from a timer, and tells which is which")
check(GuildOSDB == nil or GuildOSDB.probeChannel == nil, "nothing is saved before the verdict")
advance(clock + 20)
local r = GuildOSDB.probeChannel
check(r and r.timer == true and r.click == true and r.heard.timer == true and r.heard.click == true and type(r.at) == "number",
  "timer, click, heard and when are kept in GuildOSDB.probeChannel")
check(not stillJoined() and #left == 1 and left[1] == run.name, "the channel is left, and it is the one that was joined")
check(not listening("CHAT_MSG_ADDON"), "and the probe stops listening")
check(said("GuildOSDB.probeChannel"), "the verdict says where it was saved")
check(sent[1].prefix == "GuildOSProbe" and run.name:find("^GOSProbe"), "on the probe's own prefix and a channel of its own")
local hide = filters[1] and filters[1].fn
check(#filters >= 1 and filters[1].event == "CHAT_MSG_CHANNEL_NOTICE", "a filter is on the channel notices")
-- The client hands arg 4 as "5. Name" and arg 9 as the base name.
check(hide(nil, nil, "x", "y", "z", "5. " .. run.name, "", 0, 0, 5, run.name) == true, "the notice of the probe's channel, as the client numbers it, is hidden")
check(hide(nil, nil, "x", "y", "z", "5. " .. run.name) == true, "and by the numbered form alone")
check(hide(nil, nil, "x", "y", "z", run.name, "", 0, 0, 5, run.name) == true, "and by the bare name")
check(not hide(nil, nil, "x", "y", "z", "1. General", "", 0, 0, 1, "General") and not hide(nil, nil, "x", "y", "z", "6. GOSProbe0001"),
  "no other channel's notice is")
check(not hide(nil, nil, "x", "y", "z", nil), "an absent channel is nobody's")
check(GuildOSDB.probeChannelOpen == nil, "nothing is kept as running after the verdict")

-- ── 2. Forever drops what a timer sends ─────────────────────────────────
Probe = load({ blockTimer = true })
run = fromCommand(Probe)
advance(clock + 20)
r = GuildOSDB.probeChannel
check(r.click == true and r.timer == false and r.heard.click == true and r.heard.timer == false,
  "a timer's message that the game drops is recorded as not sent and not heard")
check(not stillJoined(), "and the channel is left all the same")

-- ── 3. A channel with a number only a moment late ──────────────────────
Probe = load({ slowJoin = true })
run = fromCommand(Probe)
check(#sent == 0 and run.clickSkipped == "no channel number" and run.click == nil, "the command's message cannot go before the channel has a number: skipped, not refused")
check(said("press the command or the button again"), "and the player is told plainly that a second press is needed")
check(GuildOSDB.probeChannelOpen == run.name, "the open channel is kept in GuildOSDB while the probe runs")
advance(clock + 3)
check(#sent == 1 and not sent[1].hardware, "the timer's message goes once the channel has a number")
hardware = true
check(Probe:RunChannel() == run, "a second press while it runs retries the click")
hardware = false
check(#sent == 2 and sent[2].hardware and sent[2].channel == "CHANNEL", "from the new key press, which is the attempt that counts")
check(Probe:RunChannel() == nil and said("already running"), "a third has nothing to retry")
advance(clock + 20)
r = GuildOSDB.probeChannel
check(r.click == true and r.clickSkipped == nil and r.timer == true and r.heard.click == true and r.heard.timer == true,
  "the retried click is the result, and nothing is left saying it was skipped")
check(not stillJoined() and GuildOSDB.probeChannelOpen == nil, "the channel is left")

Probe = load({ slowJoin = true })
run = fromCommand(Probe)
advance(clock + 20)
r = GuildOSDB.probeChannel
check(r.click == nil and r.clickSkipped == "no channel number" and r.timer == true, "with no second press the click stays unknown, and says why")
check(said("not tried"), "and the printed line says it was not tried, not that it failed")
check(not stillJoined(), "and the channel is left")

-- A /reload inside the window loses the leave timer: the next load leaves the channel.
Probe = load()
GuildOSDB = { probeChannelOpen = "GOSProbe5555" }
joined["GOSProbe5555"] = { id = 9, at = 0 }
Probe:LeaveStaleChannel()
check(not joined["GOSProbe5555"], "a channel left open by a /reload is left on the next load")
check(GuildOSDB.probeChannelOpen == "GOSProbe5555", "and its name stays until the game has been seen to let go of it")
advance(clock + 30)
check(GuildOSDB.probeChannelOpen == nil, "then it goes")
check(#left == 1, "and a channel that went is not left twice")
check(pcall(Probe.LeaveStaleChannel, Probe), "and with none open it is nothing")

-- A leave from a timer that the game drops: the name stays, and it is tried again a bounded number of times.
Probe = load({ leaveBlocked = function() return true end })
GuildOSDB = { probeChannelOpen = "GOSProbe5555" }
joined["GOSProbe5555"] = { id = 9, at = 0 }
Probe:LeaveStaleChannel()
advance(clock + 600)
check(joined["GOSProbe5555"] and GuildOSDB.probeChannelOpen == "GOSProbe5555", "a blocked leave forgets nothing")
local triedLeaving = #left
check(triedLeaving > 1 and triedLeaving <= 6, "and is tried again, a few times: " .. triedLeaving)
advance(clock + 3600)
check(#left == triedLeaving, "and then it stops")

-- It lets go on a later try: confirmed, and the name goes.
local blockedTries = 2
Probe = load({ leaveBlocked = function() blockedTries = blockedTries - 1; return blockedTries >= 0 end })
GuildOSDB = { probeChannelOpen = "GOSProbe5555" }
joined["GOSProbe5555"] = { id = 9, at = 0 }
Probe:LeaveStaleChannel()
advance(clock + 600)
check(not joined["GOSProbe5555"] and GuildOSDB.probeChannelOpen == nil, "the try that works clears the name")

-- A key press where every timer failed: the next run takes it, and its own name does not lose the old one's tries.
Probe = load({ leaveBlocked = function() return true end })
GuildOSDB = { probeChannelOpen = "GOSProbe5555" }
joined["GOSProbe5555"] = { id = 9, at = 0 }
run = fromCommand(Probe)
check(not joined["GOSProbe5555"], "the next run's key press leaves it")
check(GuildOSDB.probeChannelOpen == run.name, "and the run keeps its own name")
advance(clock + 11)
check(GuildOSDB.probeChannelOpen == run.name, "and the old channel's next look, coming due in the middle of the run, leaves that name alone")

-- The verdict's own leave comes from a timer too.
Probe = load({ leaveBlocked = function() return true end })
run = fromCommand(Probe)
advance(clock + 20)
check(GuildOSDB.probeChannel and joined[run.name] and GuildOSDB.probeChannelOpen == run.name, "a verdict whose leave was dropped keeps the name for the next login")
advance(clock + 600)
triedLeaving = #left
check(triedLeaving > 1 and triedLeaving <= 6, "and tries again a few times: " .. triedLeaving)

-- The same, by the road a login takes: the real InitModules, and no direct call. The channels are not
-- joined yet at PLAYER_LOGIN, so nothing happens at once.
local function logIn(stale)
  local P = load()
  function GetGuildInfo() return "Ordem", "Rank", 5 end
  function GetNumGuildMembers() return 0 end
  GuildOSDB = { probeChannelOpen = stale }
  GuildOS.db = { settings = {} }
  joined[stale] = { id = 9, at = 0 }
  GuildOS:InitModules()
  return P
end
Probe = logIn("GOSProbe5555")
check(joined["GOSProbe5555"] and GuildOSDB.probeChannelOpen == "GOSProbe5555", "at login the old channel is left alone: the game has not joined it yet")
advance(clock + 30)
check(not joined["GOSProbe5555"] and GuildOSDB.probeChannelOpen == nil and left[1] == "GOSProbe5555", "a moment later the real start has left it")
check(#left == 1, "once")

-- The leftover's "Left Channel" notice is hidden too: the filter goes on before the leave, at login as in a run,
-- and comes off once the leave is over.
do
  local P = logIn("GOSProbe7777")
  check(#filters == 0, "no filter before anything is left")
  local filterAtLeave
  local realLeave = LeaveChannelByName
  LeaveChannelByName = function(name) filterAtLeave = #filters; realLeave(name) end
  advance(clock + 16)
  LeaveChannelByName = realLeave
  check(left[1] == "GOSProbe7777" and filterAtLeave == 1 and filters[1].event == "CHAT_MSG_CHANNEL_NOTICE",
    "the notice filter is on when the leftover is left")
  local hideIt = filters[1].fn
  check(hideIt(nil, nil, "YOU_LEFT", "", "", "9. GOSProbe7777", "", 0, 0, 9, "GOSProbe7777") == true,
    "and hides its Left Channel notice")
  check(not hideIt(nil, nil, "YOU_LEFT", "", "", "1. General", "", 0, 0, 1, "General"), "and no other channel's")
  check(P._channelName == "GOSProbe7777", "the leftover's name is the one the filter reads")
  advance(clock + 60)
  check(GuildOSDB.probeChannelOpen == nil and #filters == 0, "once it is gone the filter comes off")
  run = fromCommand(P)
  check(#filters == 1, "and a run puts it on again")
  advance(clock + 60)
  check(#filters == 0 and not stillJoined(), "and takes it off after its verdict")
end

-- A run that starts first has to take the old name out before it writes its own over it, and the start's
-- wait coming due in the middle of that run must not end the run.
Probe = logIn("GOSProbe5555")
advance(clock + 8)
run = fromCommand(Probe)
check(not joined["GOSProbe5555"] and left[1] == "GOSProbe5555", "the next run leaves the old channel before it joins its own")
check(GuildOSDB.probeChannelOpen == run.name, "and the name kept is its own")
advance(clock + 8)
check(Probe._channel == run and joined[run.name] and GuildOSDB.probeChannelOpen == run.name, "the start's wait coming due leaves a running probe alone")
advance(clock + 20)
check(not stillJoined() and GuildOSDB.probeChannelOpen == nil and GuildOSDB.probeChannel, "and the run ends as any other")

-- ── 4. Hearing is not believing ─────────────────────────────────────────
Probe = load({ echo = function() return "somebody else's text" end })
run = fromCommand(Probe)
advance(clock + 20)
r = GuildOSDB.probeChannel
check(r.timer == true and r.click == true and r.heard.timer == false and r.heard.click == false,
  "only the probe's own text counts as an echo")

-- ── 5. Errors never keep the channel ────────────────────────────────────
Probe = load({ joinRaises = true })
check(pcall(Probe.RunChannel, Probe), "a join that raises does not raise out of the command")
advance(clock + 20)
r = GuildOSDB.probeChannel
check(r and r.timer == nil and r.click == nil and r.joined == false, "and the verdict says nothing was tried")
check(#left == 1 and not stillJoined(), "the channel is left even so")

Probe = load({ sendRaises = true })
check(pcall(Probe.RunChannel, Probe), "a send that raises does not raise out of the command")
advance(clock + 20)
r = GuildOSDB.probeChannel
check(r and r.timer == false and r.click == false and not stillJoined(), "the channel is left after a send that failed")

-- ── 6. Refusals, and a second run ───────────────────────────────────────
Probe = load({ combat = true })
check(Probe:RunChannel() == nil and not stillJoined() and said("combat"), "it does not run in combat")
Probe = load()
run = fromCommand(Probe)
check(Probe:RunChannel() == nil and said("already running"), "it does not run twice at once")
advance(clock + 20)
check(not stillJoined(), "the first still ends")
local again = fromCommand(Probe)
check(again and again ~= run, "and it can run again after the verdict")
advance(clock + 20)
check(not stillJoined(), "and ends again")

-- ── 8. By itself, once a game build (#535) ───────────────────────────────
-- An officer who never typed the command never sent a hello: the probe runs by itself, silently, a moment after
-- login, once the game's own channels are in, out of combat, chat lockdown and encounters.
local function autoLoad(o, db)
  local P = load(o)
  function GetGuildInfo() return "Ordem", "Rank", 5 end
  function GetNumGuildMembers() return 0 end
  GuildOSDB = type(db) == "function" and db(GuildOS.Client.build) or db or {}
  GuildOS.db = { settings = {} }
  GuildOS:ArmChannelGate()
  GuildOS:InitModules()
  fire("PLAYER_ENTERING_WORLD")
  return P
end
local Compat
-- The stub start leaves out most modules, and says so once: anything else printed is the probe's.
local function quiet()
  for _, line in ipairs(printed) do
    if not line:find("start-up problem", 1, true) then return false end
  end
  return true
end

Probe = autoLoad()
Compat = GuildOS.Compat
check(Compat.ChannelAddonState() == "pending" and Probe:AutoChannelWanted(), "WoW: Forever with no measure: the check is pending")
local fam = { _hiSaid = false, Active = function() return true end, SayHi = function(self) self.said = true end }
local repaints = 0
GuildOS.Family, GuildOS.FamilyHealth = fam, { _Changed = function() repaints = repaints + 1 end }
advance(clock + Probe.AUTO_WAIT - 1)
check(#sent == 0 and not stillJoined(), "nothing in the first seconds after login")
advance(clock + 2)
check(#sent == 0 and stillJoined(), "then the channel is joined (the game's channels are in)")
advance(clock + 3)
check(#sent == 1 and not sent[1].hardware and sent[1].text:find(" timer$"), "one message, from a timer, and no click")
check(not stillJoined(), "the channel goes as soon as its message came back, well before the command's wait")
r = GuildOSDB.probeChannel
check(r and r.auto == true and r.timer == true and r.heard.timer == true and tostring(r.build) == tostring(GuildOS.Client.build),
  "the measure is kept as the command's, on this build, marked automatic")
check(quiet(), "and nothing at all is printed: " .. table.concat(printed, " / "))
check(Compat.ChannelAddonOK() and Compat.ChannelAddonState() == "on", "it takes effect at once, with no /reload")
check(fam.said and repaints >= 1, "the family's hello goes now and the Family tab repaints")
advance(clock + 30)
check(GuildOSDB.probeChannelOpen == nil and #filters == 0, "no channel kept as open, and the notice filter is off again")
advance(clock + 7200)
check(#sent == 1 and #left == 1, "it does not run again on the same build")

-- A measure on this build already: nothing runs; one of another build: it runs again.
Probe = autoLoad(nil, function(build) return { probeChannel = { timer = true, heard = { timer = true }, build = build } } end)
advance(clock + 7200)
check(#sent == 0 and not next(joined) and #left == 0, "a measure on this build: no run at all")
Probe = autoLoad(nil, function(build) return { probeChannel = { timer = false, heard = { timer = false }, build = build } } end)
advance(clock + 7200)
check(#sent == 0 and Probe.AutoChannelWanted and not Probe:AutoChannelWanted() and GuildOS.Compat.ChannelAddonState() == "off",
  "nor a refusal measured on this build: it is off, and said so")
Probe = autoLoad(nil, { probeChannel = { timer = true, heard = { timer = true }, build = "1" } })
advance(clock + 60)
check(#sent == 1 and GuildOSDB.probeChannel.auto and tostring(GuildOSDB.probeChannel.build) ~= "1", "a measure of another build: it runs on the new one")

-- What stands in the way: looked at again later, a bounded number of times.
do
  local o = { combat = true }
  Probe = autoLoad(o)
  advance(clock + Probe.AUTO_WAIT + 1)
  check(#sent == 0 and not stillJoined() and Probe:AutoChannelWhy() == "combat", "not in combat: skipped, and why")
  check(GuildOS.Compat.ChannelAddonState() == "pending", "still pending")
  o.combat, o.encounter = false, true
  advance(clock + Probe.AUTO_RETRY)
  check(#sent == 0 and Probe:AutoChannelWhy() == "combat", "nor in an encounter")
  o.encounter, o.lockdown = false, true
  advance(clock + Probe.AUTO_RETRY)
  check(#sent == 0 and Probe:AutoChannelWhy() == "lockdown", "nor while the game holds chat")
  o.lockdown = false
  advance(clock + Probe.AUTO_RETRY + 5)
  check(#sent == 1 and GuildOSDB.probeChannel and GuildOSDB.probeChannel.timer == true and Probe:AutoChannelWhy() == nil,
    "once the fight is over it runs, and nothing is left saying why it waited")
  check(quiet(), "silently")
end

do
  local list = {}
  for i = 1, 9 do list[#list + 1] = i; list[#list + 1] = "Chan" .. i end
  Probe = autoLoad({ channelList = list })
  advance(clock + 24 * 3600)
  local why, final = Probe:AutoChannelWhy()
  check(#sent == 0 and not next(joined) and why == "channels" and final, "with nine channels joined it never takes the tenth")
  check(Probe._auto.tries == Probe.AUTO_TRIES, "and stops looking after AUTO_TRIES looks: " .. tostring(Probe._auto.tries))
end

-- The game's channels not in yet (the gate closed): it waits for them.
Probe = load()
GuildOSDB, GuildOS.db = {}, { settings = {} }
GuildOS:ArmChannelGate()
Probe._auto = { tries = 0 }
check(Probe:AutoChannel() == nil and Probe:AutoChannelWhy() == "wait" and not next(joined), "before the game's channels: waits")

-- A join that never comes: nothing kept as a measure, the channel left, and another look later.
Probe = autoLoad({ joinRaises = true })
advance(clock + Probe.AUTO_WAIT + Probe.CHANNEL_WAIT + 1)
check(GuildOSDB.probeChannel == nil and Probe:AutoChannelWhy() == "nojoin" and not stillJoined() and #left >= 1,
  "a join that failed is no verdict: nothing saved, the channel left, and why")
check(quiet(), "and nothing printed")

-- Forever refuses the timer's message: measured off, said nowhere but the status, not tried again.
Probe = autoLoad({ blockTimer = true })
advance(clock + Probe.AUTO_WAIT + Probe.CHANNEL_WAIT + 5)
r = GuildOSDB.probeChannel
check(r and r.timer == false and r.auto and GuildOS.Compat.ChannelAddonState() == "off" and select(2, GuildOS.Compat.ChannelAddonState()) == "refused",
  "a refused timer message: off, and why")
check(quiet() and not stillJoined(), "silently, and the channel left")
-- (The game's lockdown answer makes the send queue retry that one message: count probe channels, not sends.)
local function channelsUsed()
  local names = {}
  for _, m in ipairs(sent) do names[m.text:match("^(%S+)")] = true end
  local n = 0
  for _ in pairs(names) do n = n + 1 end
  return n
end
check(channelsUsed() == 1, "one run")
advance(clock + 7200)
check(channelsUsed() == 1, "and not tried again this build")

-- A channel whose number comes late: the timer's message is tried again until it has one.
Probe = autoLoad({ slowJoin = true })
advance(clock + Probe.AUTO_WAIT + 10)
check(#sent == 1 and GuildOSDB.probeChannel and GuildOSDB.probeChannel.timer == true, "a number that comes late: the timer's message waits for it")

-- The player's command in the middle of the automatic run takes it over, with its click and its verdict said.
Probe = autoLoad()
advance(clock + Probe.AUTO_WAIT + 0.5)
local autoRun = Probe._channel
check(autoRun and autoRun.auto, "the automatic run is going")
run = fromCommand(Probe)
check(run == autoRun and not run.auto and sent[#sent].hardware and said("Channel probe:"), "the command takes it over, with a click from its key press")
advance(clock + 30)
check(said("GuildOSDB.probeChannel") and GuildOSDB.probeChannel.click == true and GuildOSDB.probeChannel.timer == true,
  "and its verdict is printed and kept")
check(not stillJoined(), "and the channel goes")

-- Anniversary and retail measure nothing by themselves: their channels take addon messages unless measured not to.
Probe = load()
GuildOS.Client.isAnniversary = true
check(not Probe:AutoChannelWanted() and GuildOS.Compat.ChannelAddonState() == "on", "TBC Anniversary: nothing to measure")
GuildOS.Client.isAnniversary = nil

-- ── 7. The command ──────────────────────────────────────────────────────
local f = io.open(ADDON .. "/Core/Commands.lua", "rb")
local src = f:read("*a")
f:close()
check(src:find('msg == "debug probe channel"', 1, true) and src:find("Probe:RunChannel()", 1, true), "/gos debug probe channel runs it")

-- The Audit panel's button reads the result: not before the verdict is out.
check(Probe.CHANNEL_WAIT == 15, "the wait until the verdict is the module's to say")
f = io.open(ADDON .. "/UI/AuditPanel.lua", "rb")
src = f:read("*a")
f:close()
check(src:find("C_Timer.After(GuildOS.Probe.CHANNEL_WAIT + 1,", 1, true), "the Audit panel refreshes one second after the verdict")
check(not src:find("C_Timer.After(8,", 1, true), "and not eight seconds in, with the verdict still seven away")

print(("probe-channel: %d checks passed"):format(checks))
