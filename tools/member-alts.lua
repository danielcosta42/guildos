-- A member's alts on the member card (issue #546), run against the real Core/Core.lua,
-- Core/Compat.lua, Core/Utils.lua and UI/MemberDetail.lua under a stubbed WoW: Forever client.
--
-- The card's "Linked characters" section was drawn only for an officer or for the member's own
-- character: any other member opening a main's card saw no alt at all (the roster's hover card,
-- RosterCard, names them to everybody). This proves the section's mode (MemberAltsMode): officers
-- and the member's own character manage it, anybody else sees the group read-only, nothing shows
-- for a character with no group; that a Forever group of "First Surname" names (the hyphen of
-- "Chehul-Costa" being the surname's space) counts as one group; and that the card wires the
-- mode: Set as main, Unlink and Add alt only when it manages.
--
--   luajit -e 'ADDON="."' tools/member-alts.lua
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

-- ── The client: WoW: Forever, a realm the client names but that sets nobody apart ──
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function CreateFrame()
  local f = {}
  function f:RegisterEvent() end
  function f:SetScript() end
  return f
end
function GetServerTime() return 1757800000 end
function IsInGuild() return true end
function hooksecurefunc() end
function debugstack() return "" end
WOW_PROJECT_MAINLINE, WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 1, 5, 99
function GetBuildInfo() return "1.60.1", "70450", "", 16001 end
function GetRealmName() return "Classic Beta PvE" end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }   -- Forever names carry a surname
function UnitName(unit) if unit == "player" then return "Ana" end end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
C_Timer = { After = function() end }
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }

dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
GuildOS.UI, GuildOS.Colors = GuildOS.UI or {}, GuildOS.Colors or {}
dofile(ADDON .. "/UI/MemberDetail.lua")
check(not GuildOS:RealmBound() and GuildOS.Client.has.surnames, "the harness is a WoW: Forever client, with surnames")

-- ── 1. The mode, pure ───────────────────────────────────────────────────
local mode = function(...) return GuildOS:MemberAltsMode(...) end
check(mode(true, false, 1) == "manage", "an officer manages any card, even one with no group (Add alt)")
check(mode(true, false, 3) == "manage", "an officer manages a card with a group")
check(mode(false, true, 1) == "manage", "a member manages their own character's card")
check(mode(false, true, 2) == "manage", "and their own group")
check(mode(false, false, 2) == "view", "a member sees another member's alts (#546)")
check(mode(false, false, 5) == "view", "every one of them")
check(mode(false, false, 1) == nil, "a character with no group shows no section to a member")
check(mode(false, false, nil) == nil and mode(nil, nil, "x") == nil, "a missing or odd count is no group")

-- ── 2. A Forever group of First-Surname names ───────────────────────────
-- The roster says "Chehul Costa", chat and addon senders "Chehul-Costa": the key keeps the whole name.
local main = GuildOS:GetPlayerKey("Chehul Costa")
local alt1 = GuildOS:GetPlayerKey(GuildOS:SenderName("Ana-Costa"))
local alt2 = GuildOS:GetPlayerKey("Anne-Marie")
check(main and main:find("Chehul Costa", 1, true) == 1, "a First Surname key keeps the surname")
check(alt1 and alt1:find("Ana Costa", 1, true) == 1, "a sender's First-Surname is the roster's First Surname")
check(GuildOS:LocalMemberKey(main) == main and GuildOS:LocalMemberKey(alt1) == alt1,
  "the keys are stable through LocalMemberKey (split on the first hyphen, rejoined)")
GuildOS.db = { altLinks = { [alt1] = main, [alt2] = main } }
local group = GuildOS:GetLinkedChars(main)
check(#group == 3 and group[1] == main, "the main's group holds the main first and both alts")
check(mode(false, false, #group) == "view", "so a member opening the main's card sees its alts")
check(mode(false, false, #GuildOS:GetLinkedChars(alt1)) == "view", "and opening an alt's card sees its group")
check(#GuildOS:GetLinkedChars(GuildOS:GetPlayerKey("Bob")) == 1, "a character linked to nobody is a group of one")

-- ── 3. The card wires the mode ──────────────────────────────────────────
local f = assert(io.open(ADDON .. "/UI/MemberDetail.lua", "rb"))
local src = f:read("*a")
f:close()
check(not src:find("if GuildOS:IsOfficer() or isSelfManage then", 1, true),
  "the section is no longer drawn for officers and the member's own character only")
check(src:find("GuildOS:MemberAltsMode(GuildOS:IsOfficer(), isSelfManage, #linkedKeys)", 1, true) ~= nil,
  "the section asks MemberAltsMode with the group's size")
check(src:find("row.setMain:SetShown(manage and not isMain)", 1, true) ~= nil, "Set as main only when it manages")
check(src:find("row.unlink:SetShown(manage and not isSelf)", 1, true) ~= nil, "Unlink only when it manages")
local guard = src:find("        if manage then\n", 1, true)
local add = src:find('kept(child, "alt.add"', 1, true)
local actions = src:find("yOff = placeActions(child, buttons, yOff, contentWidth) - SP.UNIT", 1, true)
check(guard and add and actions and guard < add and add < actions, "Add alt and the group's buttons only when it manages")
check(src:find("(manage and not GuildOS:IsOfficer())", 1, true) ~= nil,
  "the \"add your own alts\" hint is for a member managing their own card, not one only viewing")

print(string.format("member-alts: %d checks passed", checks))
