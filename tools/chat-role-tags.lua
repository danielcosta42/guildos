-- Role tags in guild chat (issue #683, Discord max_morgan): [GM] on the Guild Master, [O] on an officer, [RL] on a raid
-- lead (a core's leader, or a rank the officers count as raid leaders), one tag a member, the highest; each tag's text
-- the player's own, empty to hide it. Run against the real Modules/ChatTweaks.lua.
--
--   luajit -e 'ADDON="."' tools/chat-role-tags.lua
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

function GetRealmName() return "Realm" end
function GetTime() return 100 end
function CreateFrame()
  return { RegisterEvent = function() end, SetScript = function() end }
end
local filters = {}
function ChatFrame_AddMessageEventFilter(event, fn) filters[event] = filters[event] or fn end

local ROSTER = {
  -- name, rankName, rankIndex, level, ..., classFile (11th)
  { "Gina-Realm", "Guild Master", 0, 60 },
  { "Otto-Realm", "Officer", 1, 60 },
  { "Rhea-Realm", "Raider", 3, 60 },     -- a core's leader
  { "Ravi-Realm", "Raid Lead", 2, 60 },  -- a raid leader rank
  { "Mia-Realm", "Raider", 3, 60 },
}
GuildOS = {
  L = setmetatable({}, { __index = function(_, k) return k end }),
  Compat = { RegisterEvent = function() end, IsSecret = function() return false end },
  db = { settings = { officerMaxRank = 1 }, raidLeaderRanks = { ["Raid Lead"] = true },
         cores = { Alfa = { leader = "Rhea" }, Beta = { leader = "" } } },
  Perf = { Start = function() return 0 end, Stop = function() end },
}
function GuildOS.RosterCount() return #ROSTER end
function GuildOS.RosterInfo(i)
  local r = ROSTER[i]
  return r[1], r[2], r[3], r[4], nil, nil, nil, nil, true, nil, "WARRIOR"
end
function GuildOS:GetPlayerKey(name, realm) return name .. "-" .. (realm or "Realm") end
function GuildOS:Coalesce() end
function GuildOS:Utf8Head(s, n)
  local i, count = 1, 0
  while i <= #s and count < n do
    local c = s:byte(i)
    i = i + ((c >= 240 and 4) or (c >= 224 and 3) or (c >= 192 and 2) or 1)
    count = count + 1
  end
  return s:sub(1, i - 1)
end

dofile(ADDON .. "/Modules/ChatTweaks.lua")
local CT = GuildOS.ChatTweaks

-- ── Pure: who gets which tag ─────────────────────────────────────────────
check(CT.RoleOf(0, "GM", 1, {}, false) == "gm", "rank 0 is the Guild Master")
check(CT.RoleOf(1, "Officer", 1, {}, false) == "officer", "up to the officer threshold: an officer")
check(CT.RoleOf(2, "Officer Alt", 2, {}, true) == "officer", "the highest tag wins: an officer who leads a core is an officer")
check(CT.RoleOf(3, "Raider", 1, {}, true) == "rl", "a core's leader is a raid lead")
check(CT.RoleOf(2, "Raid Lead", 1, { ["Raid Lead"] = true }, false) == "rl", "a raid leader rank is a raid lead")
check(CT.RoleOf(3, "Raider", 1, { ["Raid Lead"] = true }, false) == nil, "everybody else has none")
check(CT.RoleOf(nil, nil, 1, {}, false) == nil, "a line with no rank has none")

-- ── Pure: the tag's text ────────────────────────────────────────────────
check(CT.RoleText("gm", {}) == "GM" and CT.RoleText("officer", {}) == "O" and CT.RoleText("rl", {}) == "RL",
  "the defaults: GM, O, RL")
check(CT.RoleText("gm", { roleGM = "  Boss  " }) == "Boss", "the player's own text, trimmed")
local esc = CT.RoleText("gm", { roleGM = "|H[A]" })
check(esc == "HA", "no chat escapes nor brackets: " .. esc)
check(#CT.RoleText("officer", { roleOfficer = "Officer of the guard" }) <= 6, "at most six characters")
check(CT.RoleText("rl", { roleRL = "Líderes" }) == "Lídere", "cut on a character, never inside one")
check(CT.RoleText("rl", { roleRL = "" }) == "", "emptied: hidden")

-- ── The prefix ─────────────────────────────────────────────────────────
local cfg = { classIcon = false, level = false, altTag = false, nick = false, roleTag = true }
local p = CT:_BuildPrefix({ role = "gm" }, cfg)
check(p:find("[GM]", 1, true) and p:find("|c", 1, true) and p:find("|r", 1, true), "the GM's tag, in its colour: " .. p)
check(CT:_BuildPrefix({ role = "officer" }, cfg):find("[O]", 1, true), "an officer's")
check(CT:_BuildPrefix({ role = "rl" }, cfg):find("[RL]", 1, true), "a raid lead's")
check(CT:_BuildPrefix({ role = "rl" }, { roleTag = true, roleRL = "" }) == "", "a hidden tag leaves nothing")
check(CT:_BuildPrefix({ role = "gm" }, { roleTag = false }) == "", "the switch off: no tag")
check(CT._CfgSig({ roleTag = true }) ~= CT._CfgSig({ roleTag = false }), "the switch changes the prefix's signature")

-- ── End to end, through the chat filter ─────────────────────────────────
GuildOS.db.chatTweaks = { enabled = true, guild = true, officer = true, classIcon = false, level = false, altTag = false,
  nick = false }
CT:Initialize()
check(GuildOS.db.chatTweaks.roleTag == true and GuildOS.db.chatTweaks.roleGM == "GM", "on by default with Chat Tweaks")
CT._rosterDirty = true   -- the roster arrived (GUILD_ROSTER_UPDATE)
local f = filters.CHAT_MSG_GUILD
local function line(author)
  local _, msg = f(nil, "CHAT_MSG_GUILD", "hello", author)
  return msg
end
check(line("Gina-Realm") == "|cffe6a23c[GM]|r hello", "the Guild Master's line: " .. tostring(line("Gina-Realm")))
check(line("Otto"):find("[O]", 1, true), "an officer's line (no realm: this one)")
check(line("Rhea-Realm"):find("[RL]", 1, true), "a core leader's line")
check(line("Ravi-Realm"):find("[RL]", 1, true), "a raid leader rank's line")
check(line("Mia-Realm") == nil, "a raider's line is left alone")
check(line("Stranger-Elsewhere") == nil, "someone outside the guild too")
CT:SetRoleText("gm", "Chief")
check(GuildOS.db.chatTweaks.roleGM == "Chief" and line("Gina-Realm"):find("[Chief]", 1, true), "a new text shows at the next line")

-- The Settings page and the raid leader ranks are wired.
local settings = io.open(ADDON .. "/UI/SettingsPanel.lua"):read("*a")
check(settings:find('L["Role tag: Guild Master, officer, raid lead"]', 1, true) and settings:find("CT:SetRoleText(role, box:GetText())", 1, true),
  "Settings › Chat has the switch and a text for each tag")
local cm = io.open(ADDON .. "/Modules/CoreManager.lua"):read("*a")
check(cm:find("GuildOS.ChatTweaks._rosterDirty = true", 1, true), "a raid leader rank changed: the tags are read again")

print("chat-role-tags: " .. checks .. " checks passed")
