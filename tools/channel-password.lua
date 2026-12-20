-- The game's password box never shows for a hidden channel of ours (issue #564), run against the real Core/Core.lua
-- and Core/Compat.lua.
--
-- A join of the family's or the alliance's channel with a key the channel no longer has (a rotated key, an older relay,
-- another code), or the game rejoining one by itself, makes the client fire CHANNEL_PASSWORD_REQUEST, and its own
-- handler shows the CHAT_CHANNEL_PASSWORD box. Checked: for a channel of ours (claimed, recorded, a probe's, or the
-- family's / alliance's exact shape) the box is closed whether the game's handler ran before ours or after, the
-- owning module takes it as a refused key (said once, a fresh key asked, no join loop); a player's own channel keeps
-- its box; the shared popup frames are never written; the password is never printed.
--
--   luajit -e 'ADDON="."' tools/channel-password.lua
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

local frames, timers, clock, printed, seq, box, hides, writes

local function fire(event, ...)
  for _, f in ipairs(frames) do
    if f.events[event] and f.fn then f.fn(f, event, ...) end
  end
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

-- The game's popup: one CHAT_CHANNEL_PASSWORD box at a time, its frame guarded against any write from us.
local function newBox(name)
  local fields = { which = "CHAT_CHANNEL_PASSWORD", data = name, shown = true }
  return setmetatable({}, {
    __index = function(_, k)
      if k == "IsShown" then return function() return fields.shown end end
      return fields[k]
    end,
    __newindex = function(_, k) writes[#writes + 1] = k end,
  }), fields
end
local boxFields
local function gameShowsBox(name)   -- what the game's own handler does on CHANNEL_PASSWORD_REQUEST
  box, boxFields = newBox(name)
end

local function load()
  frames, timers, clock, printed, seq, hides, writes = {}, {}, 100, {}, 0, {}, {}
  box, boxFields = nil, nil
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
  C_Timer = { After = function(delay, fn)
    seq = seq + 1
    timers[#timers + 1] = { at = clock + delay, fn = fn, seq = seq }
  end }
  function issecretvalue() return false end
  function GetBuildInfo() return "1.15.7", "60000", "", 11507 end
  WOW_PROJECT_ID, WOW_PROJECT_CLASSIC = 2, 2
  function InCombatLockdown() return false end
  function IsInGuild() return true end
  function GetRealmName() return "Realm" end
  function UnitName() return "Tester" end
  function GetChannelName() return 0 end
  function GetChannelList() return end
  function StaticPopup_Visible(which)
    if box and boxFields.shown and boxFields.which == which then return "StaticPopup1", box end
    return nil
  end
  function StaticPopup_Hide(which, data)
    hides[#hides + 1] = { which = which, data = data }
    if box and boxFields.which == which and (not data or data == boxFields.data) then boxFields.shown = false end
  end
  EnumerateServerChannels, C_ChatInfo, Enum = nil, nil, nil
  GuildOSDB = {}
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  return GuildOS
end

local FAM, FAM_PW = "GOSFabcdef123456", "famPassword"
local ALLY, ALLY_KEY = "GOSATAGabc123", "s3cr3t"

-- The owning modules, as far as the refusal path goes: their channel, a refusal said once, a fresh key asked.
local function stubModule(G, key, chanName, shape)
  local M = { refused = {}, asked = 0 }
  function M:ChannelName() return chanName end
  function M:_Refuse(name, reason) self.refused[#self.refused + 1] = { name = name, reason = reason } end
  function M:Ask() self.asked = self.asked + 1 end
  M.IsChannelShape = shape
  G[key] = M
  return M
end

local function loadAll()
  local G = load()
  G:ArmChannelGate()
  G:RegisterOwnChannel(function() return FAM, FAM_PW end)
  -- The shapes as Family.IsChannelShape and AllianceLink.IsChannelShape read them: a digit among the hash.
  local fam = stubModule(G, "Family", FAM, function(n)
    local hash = type(n) == "string" and #n == 16 and n:match("^GOSF([a-z0-9]+)$")
    return hash and hash:find("%d") ~= nil or false
  end)
  local ally = stubModule(G, "AllianceLink", ALLY, function(n) return n == ALLY end)
  return G, fam, ally
end

local function said(text)
  for _, line in ipairs(printed) do if line:find(text, 1, true) then return true end end
  return false
end

-- ── 1. The game's handler first, then ours: the family's box is closed, the key refused, a fresh one asked ──
do
  local G, fam = loadAll()
  gameShowsBox(FAM)
  fire("CHANNEL_PASSWORD_REQUEST", FAM)
  check(not boxFields.shown, "the box for the family's channel is closed at once")
  check(#hides >= 1 and hides[1].which == "CHAT_CHANNEL_PASSWORD" and hides[1].data == FAM,
    "closed with the game's StaticPopup_Hide, for that channel only")
  check(#fam.refused == 1 and fam.refused[1].reason == "WRONG_PASSWORD" and fam.refused[1].name == FAM,
    "the family takes it as a refused key")
  check(fam.asked == 1, "and asks the guild for a fresh key")
  check(G:ChannelGateState().passwordBoxes == 1, "counted for /gos debug")
  advance(clock + 1)
  check(#writes == 0, "nothing of the shared popup frame is written")
end

-- ── 2. Ours first, the game's box after: closed a frame later ────────────
do
  local _, _, ally = loadAll()
  fire("CHANNEL_PASSWORD_REQUEST", ALLY)
  gameShowsBox(ALLY)
  check(boxFields.shown, "the box came after our handler")
  advance(clock + 0.1)
  check(not boxFields.shown, "the alliance's box is closed a frame later")
  check(#ally.refused == 1 and ally.refused[1].reason == "WRONG_PASSWORD", "the alliance takes it as a refused key")
  check(ally.asked == 1, "and asks for the code again")
  check(#writes == 0, "nothing of the shared popup frame is written")
end

-- ── 3. A player's own channel keeps its box ──────────────────────────────
do
  local _, fam, ally = loadAll()
  for _, name in ipairs({ "MyRaidChannel", "GOSFriendsofmine", "GOSAlliance" }) do
    gameShowsBox(name)
    fire("CHANNEL_PASSWORD_REQUEST", name)
    advance(clock + 1)
    check(boxFields.shown, name .. ": a player's own channel keeps the game's password box")
  end
  check(#hides == 0, "StaticPopup_Hide is never called for a player's channel")
  check(#fam.refused == 0 and #ally.refused == 0 and fam.asked == 0 and ally.asked == 0,
    "a player's channel refuses nothing of ours")
end

-- ── 4. Our box open while a player's is asked: only ours goes ────────────
do
  loadAll()
  gameShowsBox("MyRaidChannel")
  fire("CHANNEL_PASSWORD_REQUEST", FAM)   -- the family's box is not the one shown
  advance(clock + 1)
  check(boxFields.shown and boxFields.data == "MyRaidChannel", "a player's box is never closed for our request")
end

-- ── 5. Other channels of ours: a recorded one, a probe's, an old key's shape ──
do
  local G, fam = loadAll()
  function G:GetPlayerKey(name, realm) return name .. "-" .. tostring(realm) end
  G:NoteHiddenChannel("GOSATAGold999", true)
  for _, name in ipairs({ "GOSATAGold999", "GOSPROBE1234", "GOSFzzzzzz999999" }) do
    gameShowsBox(name)
    fire("CHANNEL_PASSWORD_REQUEST", name)
    check(not boxFields.shown, name .. ": closed, a hidden channel of ours")
  end
  check(#fam.refused == 0 and fam.asked == 0, "a channel not in force refuses nothing (the owner's key stands)")
end

-- ── 6. Asked again and again: closed each time, never a join, never the password ──
do
  local _, fam = loadAll()
  for _ = 1, 5 do
    gameShowsBox(FAM)
    fire("CHANNEL_PASSWORD_REQUEST", FAM)
    advance(clock + 1)
    check(not boxFields.shown, "closed every time")
  end
  check(fam.asked == 5 and #fam.refused == 5, "each goes to the module, whose own gaps hold the asks and the line")
  check(not said(FAM_PW) and not said(ALLY_KEY), "the password is never printed")
end

-- ── 7. A client without the popup API, or a number in front of the name ──
do
  local G = loadAll()
  StaticPopup_Visible, StaticPopup_Hide = nil, nil
  check(G:_OnChannelPasswordRequest(FAM) == true, "no popup API: still ours, nothing to close, no error")
  check(G.Compat.HideChannelPasswordBox(FAM) == false, "nothing closed without the API")
  check(G:_OnChannelPasswordRequest("5. " .. FAM) == true, "a numbered name is read as its channel")
  check(G:_OnChannelPasswordRequest(nil) == false and G:_OnChannelPasswordRequest("") == false, "no name: nothing")
end

-- ── 8. Source: the shared popup is only ever closed, through one helper ──
do
  local function read(path)
    local f = assert(io.open(ADDON .. "/" .. path, "r"))
    local s = f:read("*a")
    f:close()
    return s
  end
  local n, direct = 0, 0
  for _, path in ipairs({ "Core/Core.lua", "Core/Compat.lua", "Modules/Family.lua", "Modules/AllianceLink.lua",
                          "Core/Probe.lua" }) do
    local src = read(path)
    for _ in src:gmatch("pcall%(StaticPopup_Hide,") do n = n + 1 end
    for _ in src:gmatch("StaticPopup_Hide%(") do direct = direct + 1 end
    check(not src:find("JoinPermanentChannel", 1, true), path .. " never joins a saved channel with a password")
  end
  check(n == 1 and direct == 0, "StaticPopup_Hide is called in exactly one place (Compat.HideChannelPasswordBox)")
end

print(string.format("channel-password: %d checks passed", checks))
