-- The join, leave and alt popups' switches (#539: players on WoW: Forever disabled the addon over them), run against
-- the real Core/Core.lua, Core/Compat.lua, Core/Utils.lua, Core/Commands.lua (the router's line), Modules/CommSystem.lua,
-- Modules/RecruitmentSystem.lua, Modules/AltAutoDetect.lua, Modules/AltDeparture.lua and Modules/Departure.lua:
--   * every kind on by default, per character, the departure popup's older switch read as "leave";
--   * join off: no welcome popup on WoW: Forever and no intent or claim either (the other officers' clients send it,
--     #536), still sent on its own where no click is needed; no "welcome back" notice;
--   * leave off: no departure popup, no "main left" question, no orphan question, no alt-removed question;
--   * alt off: no login question about one's own alts, /gos myalts still asks;
--   * off drops what of that kind waits in the popup queue; /gos popups lists and sets them.
--
--   luajit -e 'ADDON="."' tools/popup-toggles.lua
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

local NOW = 1792000000
local me = "Daniel"
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function CreateFrame()
  local f = {}
  function f:RegisterEvent() end
  function f:SetScript() end
  function f:Hide() end
  return f
end
function hooksecurefunc() end
function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
function UnitFullName() return me, nil end
function UnitName() return me end
function GetRealmName() return "Realm" end
function GetServerTime() return NOW end
function GetTime() return NOW end
function GetLocale() return "enUS" end
date, time = os.date, os.time
function InCombatLockdown() return false end
local timers = {}
C_Timer = { After = function(d, fn) timers[#timers + 1] = { d = d, fn = fn } end,
            NewTicker = function() return { Cancel = function() end } end }
local function fireTimers()
  local due = timers
  timers = {}
  for _, t in ipairs(due) do t.fn() end
end
Enum = { SendAddonMessageResult = {} }
StaticPopupDialogs = {}
function IsInGuild() return true end
local ROSTER = { { "Arvere", 1 }, { "Daniel", 1 }, { "Zoe", 6 } }
function GetNumGuildMembers() return #ROSTER end
function GetGuildRosterInfo(i)
  local r = ROSTER[i]
  if r then return r[1], "Rank" .. r[2], r[2], 70, "Mage", "", "", "", true, 0, "MAGE" end
end
function GetGuildInfo() return "Guild", "Officer", 1 end
local chat = {}
function SendChatMessage(msg, chan) chat[#chat + 1] = { msg = msg, chan = chan } end

local registry = {}
LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
  GetLibrary = function(_, n) return registry[n] end },
  { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })
LibStub("GuildOS-LibDeflate").DecodeForWoWAddonChannel = function(_, s) return s end
LibStub("GuildOS-LibDeflate").DecompressDeflate = function(_, s) return s end

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/CommSystem.lua")
dofile(ADDON .. "/Modules/RecruitmentSystem.lua")
dofile(ADDON .. "/Modules/AltAutoDetect.lua")
dofile(ADDON .. "/Modules/AltDeparture.lua")
dofile(ADDON .. "/Modules/Departure.lua")
local CS, R, AAD, ADP, DP = GuildOS.CommSystem, GuildOS.Recruitment, GuildOS.AltAutoDetect, GuildOS.AltDeparture,
  GuildOS.Departure
CS.pendingMessages = {}
local printed = {}
GuildOS.Print = function(_, m) printed[#printed + 1] = m end
local officer = true
function GuildOS:IsOfficer() return officer end
function GuildOS:IsOnGuildDB() return true end
local needsClick = true
GuildOS.Compat.NeedsClick = function() return needsClick end
local addon = {}
CS.SendMessage = function(_, t, data) addon[#addon + 1] = { t = t, data = data } end

-- The popup queue: what was queued, by key, never drawn (the windows are UI's).
local queued = {}
local realShowWhenClear, realCancel = GuildOS.ShowWhenClear, GuildOS.CancelWhenClear
function GuildOS:ShowWhenClear(key, fn) queued[#queued + 1] = { key = key, fn = fn } end
local function wasQueued(prefix)
  for _, q in ipairs(queued) do if q.key:sub(1, #prefix) == prefix then return true end end
  return false
end
function GuildOS:ShowDeparturePopup() return nil end
function GuildOS:ShowWelcomeBackNotice() return nil end
function GuildOS:ShowMainLeftDialog() return nil end
function GuildOS:ShowAltRemovedDialog() return nil end
function GuildOS:ShowAltPrompt() return nil end
local welcomeShown = 0
R.ShowWelcomePopup = function(self)
  if #(self._pendingWelcomes or {}) > 0 then welcomeShown = welcomeShown + 1; self:_ClaimShown(self._pendingWelcomes) end
end

-- The alt questions' world: a main who left with an alt still here, and this account's own characters.
GuildOS.RosterLog = { _ready = true }
GuildOS.BulkActions = { Collect = function() return { { key = "AltX", name = "AltX" } } end,
                        Queue = function() return nil end, Busy = function() return false end }
function GuildOS:KeyOfRosterName(n) return n end
function GuildOS:WholeRoster() return true end
function GuildOS:GetLinkedChars(k) if k == "MainA" then return { "MainA", "AltX" } end return { k } end
AAD._Plan = function() return { list = { "Daniel-Alt" }, chars = { "Daniel", "Daniel-Alt" } } end

local function fresh(settings)
  GuildOS.db = { settings = settings or { officerMaxRank = 1 }, altLinks = { AltX = "MainA" },
                 recruitment = { welcomeEnabled = true, welcomeMessage = "Welcome {name}!", welcomeMessages = { "Welcome {name}!" } } }
  R._welcomedRecently, R._welcomeIntents, R._pendingWelcomes, R._joinWatch, R._drawnWelcome = {}, {}, {}, nil, nil
  GuildOS.State = GuildOS.State or {}
  GuildOS.State.departure, GuildOS.State.altDeparture = nil, nil
  AAD._prompted = nil
  timers, addon, chat, printed, queued, welcomeShown = {}, {}, {}, {}, {}, 0
  officer, needsClick, me = true, true, "Daniel"
end
local function sentKind(t)
  for _, a in ipairs(addon) do if a.t == t then return true end end
  return false
end
local MT = CS.MSG_TYPES

-- ── Defaults ─────────────────────────────────────────────────────────────
fresh()
for _, k in ipairs(GuildOS.POPUP_KINDS) do check(GuildOS:PopupOn(k), k .. " popups are on by default") end
check(#GuildOS.POPUP_KINDS == 3, "three kinds: join, leave, alt")
fresh({ officerMaxRank = 1, departurePopup = false })
check(not GuildOS:PopupOn("leave") and not DP:Enabled(), "the departure popup's older switch off reads as leave off")
check(GuildOS:PopupOn("join") and GuildOS:PopupOn("alt"), "and only as leave")
GuildOS:SetPopupOn("leave", true)
check(GuildOS:PopupOn("leave"), "a character's own choice wins over the older switch")
check(not GuildOS:SetPopupOn("nope", false), "an unknown kind is refused")

-- Per character: another character on the same guild db keeps its own.
fresh()
GuildOS:SetPopupOn("alt", false)
check(not GuildOS:PopupOn("alt"), "alt off for Daniel")
me = "Zoe"
check(GuildOS:PopupOn("alt"), "still on for another character of the account")
me = "Daniel"

-- ── Join: the welcome ────────────────────────────────────────────────────
fresh()
check(R:OnJoinWelcome("Apollin") == true, "join on: this officer takes part")
fireTimers()
check(sentKind(MT.WELCOME_INTENT) and not sentKind(MT.WELCOME_CLAIM), "join on: the intent goes out, the claim waits for the popup")
check(wasQueued("welcome"), "join on: the welcome popup is queued (WoW: Forever)")
for _, q in ipairs(queued) do if q.key == "welcome" then q.fn() end end
check(sentKind(MT.WELCOME_CLAIM) and welcomeShown == 1, "join on: the claim goes out once the popup is on screen")

fresh()
GuildOS:SetPopupOn("join", false)
check(R:OnJoinWelcome("Apollin") == false, "join off on Forever: this officer stays out of the election")
fireTimers()
check(#addon == 0, "join off: no intent and no claim, so another officer's client sends it (#536)")
check(not wasQueued("welcome") and #(R._pendingWelcomes or {}) == 0, "join off: no welcome popup")
check(#chat == 0 and #printed == 0, "join off: nothing sent, nothing printed")
-- A claim heard afterwards still marks it welcomed here, and nothing pops.
R:WelcomeHandled("Apollin", "Arvere")
check(R:RecentlyWelcomed("Apollin") and welcomeShown == 0, "join off: the other officer's welcome is still heard")

-- Turned off while the wait ran: no claim either.
fresh()
check(R:OnJoinWelcome("Apollin") == true, "join on when the game's line came")
GuildOS:SetPopupOn("join", false)
fireTimers()
check(not sentKind(MT.WELCOME_CLAIM) and not wasQueued("welcome"), "turned off during the wait: no claim, no popup")

-- Where the welcome goes out on its own (no click): no popup to turn off, it still goes.
fresh()
needsClick = false
GuildOS:SetPopupOn("join", false)
check(R:OnJoinWelcome("Apollin") == true, "no click needed: the switch changes nothing")
fireTimers()
check(sentKind(MT.WELCOME_CLAIM) and #chat == 1, "no click needed: the welcome still goes out")

-- Welcome back.
local info = { leftAt = NOW - 86400 * 10, away = 10, past = 30 }
fresh()
check(DP:OnReturn("Ret", "Ret", info) ~= nil and wasQueued("welcomeback:"), "join on: the welcome back notice")
fresh()
GuildOS:SetPopupOn("join", false)
check(DP:OnReturn("Ret", "Ret", info) ~= nil, "join off: the return is still read")
check(not wasQueued("welcomeback:") and #printed == 0, "join off: no notice, nothing printed")

-- ── Leave ────────────────────────────────────────────────────────────────
fresh()
local function nextFrame()
  for i = #timers, 1, -1 do if timers[i].d == 0 then table.remove(timers, i).fn() end end
end
local took = DP:OnGone("Gone", NOW)
nextFrame()   -- the window is asked for on the next frame, once for all of a diff (#764)
check(took ~= nil and wasQueued("departure"), "leave on: the departure popup")
ADP:OnLeave({ action = "leave", target = "MainA", id = 1 })
check(wasQueued("mainleft:"), "leave on: the main-left question")
fresh()
GuildOS:SetPopupOn("leave", false)
took = DP:OnGone("Gone", NOW)
nextFrame()
check(took == nil and not wasQueued("departure"), "leave off: no departure popup")
ADP:OnLeave({ action = "leave", target = "MainA", id = 2 })
check(not wasQueued("mainleft:"), "leave off: no main-left question")
ADP:CheckOrphans()
check(not wasQueued("mainleft:"), "leave off: no orphan question at login")
check((GuildOS.db.altOrphans or {}).MainA == nil, "leave off: the orphan is not counted as asked")
ADP.HasPending = function() return true end
ADP.TakeGroups = function() return { { key = "K", name = "K", keys = { "K" }, others = {} } } end
ADP:Flush()
check(not wasQueued("altremoved"), "leave off: no alt-removed question")
check(#printed == 0, "leave off: nothing printed")
-- The Officers' Room switch is the same one.
DP:SetEnabled(true)
check(GuildOS:PopupOn("leave"), "the Officers' Room's switch turns leave back on")

-- ── Alt ──────────────────────────────────────────────────────────────────
fresh()
AAD:OfferAtLogin()
check(wasQueued("altdetect"), "alt on: the login question")
fresh()
GuildOS:SetPopupOn("alt", false)
AAD:OfferAtLogin()
check(not wasQueued("altdetect"), "alt off: no login question")
AAD:PromptNow()
check(wasQueued("altdetect"), "alt off: /gos myalts still asks")
-- Members see it too, and their switch is the same.
fresh()
officer = false
check(GuildOS:PopupOn("alt"), "a member's alt question is on by default")
GuildOS:SetPopupOn("alt", false)
AAD:OfferAtLogin()
check(not wasQueued("altdetect"), "and a member may turn it off")

-- ── Off drops what waits in the real queue ───────────────────────────────
fresh()
GuildOS.ShowWhenClear, GuildOS.CancelWhenClear = realShowWhenClear, realCancel
local q = GuildOS._popupQueue
q.current, q.currentKey = {}, "something"   -- a window up: the rest waits
GuildOS:ShowWhenClear("welcomeback:Ret", function() end)
GuildOS:ShowWhenClear("mainleft:MainA", function() end)
GuildOS:ShowWhenClear("altdetect", function() end)
GuildOS:ShowWhenClear("digest", function() end)
local function waiting(key) for _, it in ipairs(q.items) do if it.key == key then return true end end return false end
GuildOS:SetPopupOn("join", false)
check(not waiting("welcomeback:Ret") and waiting("mainleft:MainA"), "join off drops a queued welcome back only")
GuildOS:SetPopupOn("leave", false)
GuildOS:SetPopupOn("alt", false)
check(not waiting("mainleft:MainA") and not waiting("altdetect") and waiting("digest"), "leave and alt off drop theirs, the rest stays")
q.items, q.current, q.currentKey = {}, nil, nil
GuildOS.ShowWhenClear = function(_, key, fn) queued[#queued + 1] = { key = key, fn = fn } end

-- ── /gos popups ──────────────────────────────────────────────────────────
fresh()
check(GuildOS:PopupsCommand("") and #printed == 5, "/gos popups lists the three, a title and the usage")
GuildOS:PopupsCommand("alt")
check(not GuildOS:PopupOn("alt"), "/gos popups alt flips it off")
GuildOS:PopupsCommand("ALT")
check(GuildOS:PopupOn("alt"), "and on again, any case")
GuildOS:PopupsCommand("leave off")
check(not GuildOS:PopupOn("leave"), "/gos popups leave off")
GuildOS:PopupsCommand("all off")
check(not GuildOS:PopupOn("join") and not GuildOS:PopupOn("alt"), "/gos popups all off")
GuildOS:PopupsCommand("all on")
check(GuildOS:PopupOn("join") and GuildOS:PopupOn("leave") and GuildOS:PopupOn("alt"), "/gos popups all on")
check(not GuildOS:PopupsCommand("welcome") and not GuildOS:PopupsCommand("join maybe") and not GuildOS:PopupsCommand("all"),
  "a wrong word prints the usage and changes nothing")
local fh = assert(io.open(ADDON .. "/Core/Commands.lua", "rb"))
local src = fh:read("*a")
fh:close()
check(src:find('msg == "popups" or msg:match("^popups%s")', 1, true) and src:find("GuildOS:PopupsCommand(", 1, true),
  "the router sends /gos popups to it")

print(("popup-toggles: %d checks passed"):format(checks))
