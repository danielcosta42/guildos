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
-- (thanks Justice): while ours is out, the closed ones stop listening for the answer, and one that opened anyway
-- is closed again; one the player had open is left alone.
do
  C, calls = load("forever")
  local function frame(shown, registered)
    local f = { shown = shown, ev = { WHO_LIST_UPDATE = registered } }
    function f:IsShown() return self.shown end
    function f:IsVisible() return self.shown end
    function f:Hide() self.shown = false end
    function f:IsEventRegistered(e) return self.ev[e] == true end
    function f:UnregisterEvent(e) self.ev[e] = nil end
    function f:RegisterEvent(e) self.ev[e] = true end
    return f
  end
  FriendsFrame, LFGParentFrame, LFGWhoListFrame = frame(false, true), frame(false, true), frame(false, true)
  local hidden = {}
  HideUIPanel = function(f) hidden[#hidden + 1] = f; f.shown = false end
  InCombatLockdown = function() return false end
  C.SetWhoToUI(true)
  check(C._QuietWhoActive() and not FriendsFrame:IsEventRegistered("WHO_LIST_UPDATE")
    and not LFGParentFrame:IsEventRegistered("WHO_LIST_UPDATE") and not LFGWhoListFrame:IsEventRegistered("WHO_LIST_UPDATE"),
    "our /who out: the game's closed Who frames do not hear its answer")
  LFGParentFrame.shown = true   -- opened anyway, by something else in the client
  C.SetWhoToUI(false)
  check(not C._QuietWhoActive() and FriendsFrame:IsEventRegistered("WHO_LIST_UPDATE")
    and LFGParentFrame:IsEventRegistered("WHO_LIST_UPDATE") and LFGWhoListFrame:IsEventRegistered("WHO_LIST_UPDATE"),
    "the answer in: they listen again")
  check(not LFGParentFrame.shown and hidden[1] == LFGParentFrame, "and the LFG window our /who opened is closed again")
  -- The player had the Who list open: it keeps listening, stays open, and the flag stays on for it.
  FriendsFrame, LFGParentFrame, LFGWhoListFrame = frame(true, true), nil, nil
  WhoFrame = frame(true, true)
  C.SetWhoToUI(true)
  check(FriendsFrame:IsEventRegistered("WHO_LIST_UPDATE") and WhoFrame:IsEventRegistered("WHO_LIST_UPDATE"),
    "a Who list the player has open keeps listening")
  C.SetWhoToUI(false)
  check(FriendsFrame.shown and WhoFrame.shown, "and stays open")
  FriendsFrame, WhoFrame, HideUIPanel, InCombatLockdown = nil, nil, nil, nil
end

print(("who-name: %d checks passed"):format(checks))
