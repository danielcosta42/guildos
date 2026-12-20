-- /who on both clients (issue #71), run against the real Core/Core.lua and Core/Compat.lua.
--
-- Compat.SetWhoToUI looked for C_FriendList.SetWhoToUI, but the function is SetWhoToUi (lower
-- case i) on every client, so it did nothing on either. And the roster's "Who" sent
-- "n-" .. name, which a name with a surname breaks; Forever's own UI builds the exact filter as
-- WHO_TAG_EXACT .. C_NameUtil.ReplaceSurnameSeparatorWithLinkSeparator(name).
--
--   luajit -e 'ADDON="."' tools/who-name.lua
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

local function load(game)
  DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  function CreateFrame()
    local f = {}
    function f:RegisterEvent() end
    function f:SetScript() end
    return f
  end
  function hooksecurefunc() end
  local calls = {}
  if game == "forever" then
    function GetBuildInfo() return "1.60.1", "70170", "", 16001 end
    WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
    WHO_TAG_EXACT = "x-"
    C_NameUtil = { ReplaceSurnameSeparatorWithLinkSeparator = function(n) return (n:gsub(" ", "-")) end }
    C_FriendList = { SetWhoToUi = function(v) calls[#calls + 1] = { "SetWhoToUi", v } end,
                     SendWho = function(f) calls[#calls + 1] = { "SendWho", f } end }
    SetWhoToUI = nil
  else
    function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
    WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
    WHO_TAG_EXACT, C_NameUtil = "x-", nil   -- Anniversary has the tag (GlobalStrings 24206), not C_NameUtil
    C_FriendList = { SetWhoToUi = function(v) calls[#calls + 1] = { "SetWhoToUi", v } end,
                     SendWho = function(f) calls[#calls + 1] = { "SendWho", f } end }
  end
  function GetRealmName() return "Realm" end
  Enum = { SendAddonMessageResult = {} }
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  return GuildOS.Compat, calls
end

local C, calls = load("forever")
C.SetWhoToUI(true)
check(calls[1] and calls[1][1] == "SetWhoToUi" and calls[1][2] == true, "Forever: SetWhoToUi (lower-case i) is the one called")
check(C.WhoExact("Raikken Shadowmaster") == "x-Raikken-Shadowmaster", "Forever: the exact filter is built the way Blizzard builds it")

C, calls = load("anniversary")
C.SetWhoToUI(false)
check(calls[1] and calls[1][1] == "SetWhoToUi" and calls[1][2] == false, "Anniversary: the same function, by its real name")
check(C.WhoExact("Grefer") == "x-Grefer", "Anniversary: the exact filter is the one its own UI sends")
WHO_TAG_EXACT = nil
check(C.WhoExact("Grefer") == 'n-"Grefer"', "a client with no exact tag gets the n-\"Name\" filter")
WhoFrame = { IsVisible = function() return true end }
C.SetWhoToUI(false)
check(calls[#calls][2] == true, "giving the flag back leaves it on while Blizzard's Who list is open")
WhoFrame, LFGWhoListFrame = nil, { IsVisible = function() return true end }
C.SetWhoToUI(false)
check(calls[#calls][2] == true, "and while Forever's only Who list, LFGWhoListFrame, is open")
LFGWhoListFrame = nil

-- The recruit sweep's slices (#467): the level band, then the client's own class name, race and zone, quoted.
LOCALIZED_CLASS_NAMES_MALE = { MAGE = "Magier" }
check(C.WhoFilter({ lmin = 68, lmax = 70 }) == "68-70", "a slice is its level band")
check(C.WhoFilter({ lmin = 70, lmax = 70, class = "MAGE", race = "Blood Elf", zone = "Shattrath City" })
      == '70-70 c-"Magier" r-"Blood Elf" z-"Shattrath City"', "with the localized class, the race and the zone")
LOCALIZED_CLASS_NAMES_MALE = nil
check(C.WhoFilter({ lmin = 70, lmax = 70, class = "MAGE" }) == '70-70 c-"MAGE"', "a client without the names asks the token")

-- The roster's Who goes through it.
local f = assert(io.open(ADDON .. "/UI/RosterFrame.lua", "rb"))
local src = f:read("*a")
f:close()
check(src:find("Compat.SendWho%(GuildOS.Compat.WhoExact%(") ~= nil and not src:find('SendWho%("n%-" %.%.'),
      "the roster's Who builds its filter with WhoExact")
f = assert(io.open(ADDON .. "/Modules/RecruitmentSystem.lua", "rb"))
src = f:read("*a")
f:close()
check(src:find("SendWho%(GuildOS.Compat.WhoExact%(sender%)%)") ~= nil, "and so does the auto-invite's /who")

-- WoW: Forever's LFG window and the Social frame's Who list opened over the screen at every /who Guild OS sent
-- (thanks Justice): while ours is out, the closed ones stop listening for the answer; one that opens in the same frame
-- as our answer is closed again; one the player opens meanwhile, or had open, is left alone. Forever only.
do
  local now = 100
  GetTime = function() return now end
  local watchers = {}
  local function frame(shown, registered)
    local f = { shown = shown, ev = { WHO_LIST_UPDATE = registered }, hooks = {} }
    function f:IsShown() return self.shown end
    function f:IsVisible() return self.shown end
    function f:Show() self.shown = true; for _, h in ipairs(self.hooks) do h(self) end end
    function f:Hide() self.shown = false end
    function f:IsEventRegistered(e) return self.ev[e] == true end
    function f:UnregisterEvent(e) self.ev[e] = nil end
    function f:RegisterEvent(e) self.ev[e] = true end
    function f:HookScript(_, fn) self.hooks[#self.hooks + 1] = fn end
    function f:SetScript(_, fn) self.onEvent = fn end
    return f
  end
  function CreateFrame() local w = frame(true, false); watchers[#watchers + 1] = w; return w end
  C, calls = load("forever")
  function CreateFrame() local w = frame(true, false); watchers[#watchers + 1] = w; return w end
  FriendsFrame, LFGParentFrame, LFGWhoListFrame = frame(false, true), frame(false, true), frame(false, true)
  local hidden = {}
  HideUIPanel = function(f) hidden[#hidden + 1] = f; f.shown = false end
  InCombatLockdown = function() return false end
  local function answer()   -- the game dispatches WHO_LIST_UPDATE: the LFG window (registered on a child) opens too
    for _, w in ipairs(watchers) do if w.ev.WHO_LIST_UPDATE and w.onEvent then w.onEvent(w, "WHO_LIST_UPDATE") end end
  end
  C.SetWhoToUI(true)
  check(C._QuietWhoActive() and not FriendsFrame:IsEventRegistered("WHO_LIST_UPDATE")
    and not LFGParentFrame:IsEventRegistered("WHO_LIST_UPDATE") and not LFGWhoListFrame:IsEventRegistered("WHO_LIST_UPDATE"),
    "Forever, our /who out: the game's closed Who frames do not hear its answer")
  now = 101
  LFGParentFrame:Show()   -- opened by our answer, in the same frame
  answer()
  C.SetWhoToUI(false)
  check(not LFGParentFrame.shown and hidden[1] == LFGParentFrame, "the LFG window our answer opened is closed again")
  check(FriendsFrame:IsEventRegistered("WHO_LIST_UPDATE") and LFGParentFrame:IsEventRegistered("WHO_LIST_UPDATE"),
    "the answer in: they listen again")
  -- The answer first, the window in the same frame after it (the other order of dispatch).
  hidden = {}
  C.SetWhoToUI(true)
  now = 102
  answer()
  C.SetWhoToUI(false)
  LFGParentFrame:Show()
  check(not LFGParentFrame.shown, "opened right after our answer, in its frame: closed too")
  -- The player opens the Social frame while ours is out, in another frame: never closed.
  now = 103
  C.SetWhoToUI(true)
  FriendsFrame:Show()
  now = 105
  answer()
  C.SetWhoToUI(false)
  check(FriendsFrame.shown, "a window the player opened meanwhile is left open")
  -- A Who list the player had open keeps listening and stays open.
  WhoFrame = frame(true, true)
  C.SetWhoToUI(true)
  check(FriendsFrame:IsEventRegistered("WHO_LIST_UPDATE") and WhoFrame:IsEventRegistered("WHO_LIST_UPDATE"),
    "a Who list the player has open keeps listening")
  now = 106
  answer()
  C.SetWhoToUI(false)
  check(FriendsFrame.shown and WhoFrame.shown, "and stays open")
  -- TBC Anniversary and retail: nothing of the kind.
  C = load("anniversary")
  FriendsFrame, WhoFrame = frame(false, true), nil
  C.SetWhoToUI(true)
  check(not C._QuietWhoActive() and FriendsFrame:IsEventRegistered("WHO_LIST_UPDATE"), "elsewhere the game's frames are left alone")
  C.SetWhoToUI(false)
  FriendsFrame, LFGParentFrame, LFGWhoListFrame, WhoFrame, HideUIPanel, InCombatLockdown, GetTime = nil, nil, nil, nil, nil, nil, nil
end

print(("who-name: %d checks passed"):format(checks))
