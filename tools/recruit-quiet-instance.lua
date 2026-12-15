-- The recruitment popup inside dungeons, raids and battlegrounds, run against the real Core/Core.lua,
-- Core/Compat.lua, Core/Utils.lua and Modules/RecruitmentSystem.lua.
--
-- The officers' timer and the members' auto recruit queued the send popup wherever the player was; the
-- queue only waited for combat, so it opened in the middle of a dungeon or a battleground. A switch per
-- character, on by default, keeps it quiet there: the tick shows nothing (and a member's tick is not
-- counted toward the session's cap), a popup queued outside stays closed once the player is in, and
-- with the switch off it opens as before.
--
--   luajit -e 'ADDON="."' tools/recruit-quiet-instance.lua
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

DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function CreateFrame()
  local f = {}
  function f:RegisterEvent() end
  function f:SetScript() end
  function f:Hide() end
  return f
end
function hooksecurefunc() end
function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
function GetRealmName() return "Realm" end
function UnitName() return "Me" end
function UnitFullName() return "Me", nil end
function IsInGuild() return true end
local myRank = 5
function GetGuildInfo() return "Guild", "Rank", myRank end
function CanGuildInvite() return false end
local ROSTER = { { "Officer", 0 }, { "Me", 5 } }
function GetNumGuildMembers() return #ROSTER end
function GetGuildRosterInfo(i) local r = ROSTER[i]; if r then return r[1], "Rank", r[2] end end
function InCombatLockdown() return false end
function time() return 1000 end
C_Timer = { After = function() end,
            NewTicker = function() return { Cancel = function() end } end }
Enum = { SendAddonMessageResult = {} }
StaticPopupDialogs = {}

-- Where the player is: outside, or inside an instance of `kind`.
local inside, kind = false, "none"
function IsInInstance() return inside, kind end
function GetInstanceInfo() return inside and "Somewhere" or nil end

local registry = {}
LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
  GetLibrary = function(_, n) return registry[n] end },
  { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })
LibStub("GuildOS-LibSerialize").Serialize = function() return "serialized" end
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/RecruitmentSystem.lua")
local R = GuildOS.Recruitment
GuildOS.CommSystem = { SendMessage = function() end, MSG_TYPES = {} }

-- The popup queue: what was queued, run by hand when its turn comes.
local queued = {}
function GuildOS:ShowWhenClear(key, fn) queued[#queued + 1] = { key = key, fn = fn } end
local shown = 0
R.ShowSendPopup = function(self) shown = shown + 1; self.popupFrame = { shown = true } end
local function drain()
  local due = queued
  queued = {}
  for _, q in ipairs(due) do q.fn() end
end

local function fresh()
  GuildOS.isGuilded, GuildOS.guildKey = true, "Guild-Realm"
  GuildOS.db = GuildOS.db or { settings = { modules = {} }, recruitParticipate = true }
  R._autoPopups, R._autoCapReached, R.popupFrame = nil, nil, nil
  R.MemberMayPost = function() return true end
  queued, shown = {}, 0
end
local function goIn(k) inside, kind = true, k end
local function goOut() inside, kind = false, "none" end

-- ── 1. On by default, per character ─────────────────────────────────
fresh()
check(GuildOS:RecruitQuietInInstances() == true, "the switch is on for a character that never chose")
goOut()
check(GuildOS:RecruitPopupQuietNow() == false, "outside an instance nothing holds the popup")

-- ── 2. Inside a dungeon, raid or battleground: no popup ─────────────
for _, k in ipairs({ "party", "raid", "pvp" }) do
  fresh()
  goIn(k)
  check(GuildOS:RecruitPopupQuietNow(), "inside (" .. k .. ") the popup holds")
  R:_OfficerTick()
  check(#queued == 0, "the officer's tick queues nothing inside (" .. k .. ")")
  R:_AutoTick()
  check(#queued == 0, "the member's tick queues nothing inside (" .. k .. ")")
  check((R._autoPopups or 0) == 0, "and is not counted toward the session's cap (" .. k .. ")")
end

-- A secret answer from the client counts as inside (Compat.InstanceState).
fresh()
goOut()
local realState = GuildOS.Compat.InstanceState
GuildOS.Compat.InstanceState = function() return true, nil, nil end
R:_OfficerTick()
check(#queued == 0, "a secret where-am-I counts as inside")
GuildOS.Compat.InstanceState = realState

-- ── 3. Outside: the popup comes as before ───────────────────────────
fresh()
goOut()
R:_OfficerTick()
check(#queued == 1 and queued[1].key == "recruitsend", "outside, the officer's tick queues the popup")
drain()
check(shown == 1, "and it opens")
R:_AutoTick()
check(#queued == 1 and R._autoPopups == 1, "the member's tick queues it and counts it")
drain()
check(shown == 2, "and it opens")

-- ── 4. Queued outside, its turn comes inside: it stays closed ───────
fresh()
goOut()
R:_OfficerTick()
check(#queued == 1, "queued outside")
goIn("party")
drain()
check(shown == 0, "drawn after the player went in, it stays closed")

-- ── 5. Switched off: the popup opens inside too ─────────────────────
fresh()
check(GuildOS:SetRecruitQuietInInstances(false), "the switch is kept")
check(GuildOS:RecruitQuietInInstances() == false, "and reads off")
goIn("raid")
-- "Hold popups until I leave" (#612), on by default, keeps it quiet inside whatever this switch says.
check(GuildOS:RecruitPopupQuietNow(), "off, but every popup held inside: still quiet")
R:_OfficerTick()
check(#queued == 0, "and the officer's tick queues nothing")
check(GuildOS:SetInstanceQuietOn(false), "the hold switch turned off")
check(not GuildOS:RecruitPopupQuietNow(), "both off: nothing holds the popup inside")
R:_OfficerTick()
check(#queued == 1, "off: the officer's tick queues it inside")
drain()
check(shown == 1, "and it opens")
local me = GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName())
check(GuildOS.db.settings.popups[me].recruitQuiet == false, "kept per character with the popup switches")
check(GuildOS:PopupOn("join") and GuildOS:PopupOn("leave") and GuildOS:PopupOn("alt"),
  "the other popup switches are untouched")
GuildOS:SetRecruitQuietInInstances(true)
R:_OfficerTick()
check(#queued == 0, "back on: inside, nothing is queued")
GuildOS:SetInstanceQuietOn(true)

print(string.format("recruit-quiet-instance: %d checks passed", checks))
