-- Secret Values on WoW: Forever, run against the real Core/Core.lua, Core/Compat.lua, Core/Utils.lua
-- and the modules that read chat payloads and group units, under a stubbed client.
--
-- Forever runs the retail Secret Values system (its API documentation marks thousands of fields).
-- In chat messaging lockdown a CHAT_MSG_* line and its sender arrive secret; a restricted unit's
-- name, class and GUID do too, and so do stats while they are restricted. Addon code may pass a
-- secret along but not match, compare, concatenate or index with it: any of those raises, and a
-- handler that raises loses the event. This proves the two Compat helpers, that every chat handler
-- that reads a payload returns before touching a secret one — and still works on a readable one —
-- that group-unit loops skip the member they cannot read, and that a secret never reaches the
-- addon-message path.
--
-- The secret here is a table whose every metamethod raises, and the string library refuses a table
-- anyway, so an unguarded `author:match(...)` or `strlower(name)` fails exactly where the client's
-- would.
--
--   luajit -e 'ADDON="."' tools/secret-values.lua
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

-- ── A secret value ─────────────────────────────────────────────────────
local SECRET_MT = {}
local function refuse() error("secret value used", 2) end
for _, k in ipairs({ "__index", "__newindex", "__concat", "__call", "__eq", "__lt", "__le", "__add", "__sub",
                     "__mul", "__div", "__mod", "__unm", "__pow", "__len" }) do
  SECRET_MT[k] = refuse
end
local function secret() return setmetatable({}, SECRET_MT) end
local function isSecret(v) return type(v) == "table" and getmetatable(v) == SECRET_MT end

-- ── The client ──────────────────────────────────────────────────────────
local frames, printed = {}, {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
StaticPopupDialogs, UISpecialFrames, CLASS_ICON_TCOORDS, RAID_CLASS_COLORS = {}, {}, {}, {}
SlashCmdList = {}
function CreateFrame()
  local f = { scripts = {}, events = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:UnregisterEvent(e) self.events[e] = nil end
  function f:SetScript(k, fn) self.scripts[k] = fn end
  function f:Show() end
  function f:Hide() end
  frames[#frames + 1] = f
  return f
end
function GetServerTime() return 1757800000 end
function GetTime() return 1000 end
function time() return 1757800000 end
function IsInGuild() return true end
function IsInRaid() return true end
function IsInGroup() return true end
function IsInInstance() return true, "party" end
function GetInstanceInfo() return "Deadmines", "party", 1, "", 5, 0, false, 36 end
function hooksecurefunc() end
function debugstack() return "" end
function GetBuildInfo() return "1.60.1", "69893", "", 16001 end
function GetRealmName() return "Forever" end
function GetUnitName() return nil end
function CanGuildInvite() return true end
function PlaySound() end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function strsplit(sep, s)
  local out, from = {}, 1
  while true do
    local i = s:find(sep, from, true)
    if not i then out[#out + 1] = s:sub(from); break end
    out[#out + 1] = s:sub(from, i - 1)
    from = i + 1
  end
  return unpack(out)
end
tinsert, strlower, strupper, strfind = table.insert, string.lower, string.upper, string.find
ERR_GUILD_JOIN_S = "%s has joined the guild."
RANDOM_ROLL_RESULT = "%s rolls %d (%d-%d)"
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end }
local registry = {}
LibStub = setmetatable({
  NewLibrary = function(_, name) registry[name] = registry[name] or {}; return registry[name] end,
  GetLibrary = function(_, name) return registry[name] end,
}, { __call = function(_, name) registry[name] = registry[name] or {}; return registry[name] end })
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }

-- The group: raid1 is readable; raid2's identity is restricted.
local SECRET_UNIT = "raid2"
function GetLocale() return "enUS" end
function GetNumGroupMembers() return 2 end
function UnitExists(unit) return unit == "raid1" or unit == "raid2" or unit == "player" end
function UnitIsConnected() return true end
-- A secret unit token is refused outright, as the client does in addon code: "Secret values are
-- only allowed during untainted execution for this argument" (issue #116).
local function refuseSecretUnit(fn, unit)
  if isSecret(unit) then error("bad argument #1 to '" .. fn .. "' (secret value)", 3) end
end
function UnitName(unit)
  refuseSecretUnit("UnitName", unit)
  if unit == "player" then return "Ana" end
  if unit == "raid1" then return "Bob", "Forever" end
  if unit == SECRET_UNIT then return secret(), secret() end
end
-- Comparing with a restricted unit comes back secret, as UnitIsUnit declares on WoW: Forever.
function UnitIsUnit(a, b)
  if a == SECRET_UNIT or b == SECRET_UNIT then return secret() end
  return a == b
end
function UnitClass(unit)
  refuseSecretUnit("UnitClass", unit)
  if unit == SECRET_UNIT then return secret(), secret() end
  return "Priest", "PRIEST"
end

dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
for _, m in ipairs({ "DataCollector", "SpecChecker", "LootRule", "LootMaster", "LootHandover", "Mentions", "NoteCommand", "RosterLog",
                     "RecruitScanner", "BanList", "RecruitmentSystem", "RaidTracker", "SoftResSystem", "GuildChat" }) do
  dofile(ADDON .. "/Modules/" .. m .. ".lua")
end
local Compat = GuildOS.Compat
local recorded = {}
GuildOS.RecordError = function(_, msg) recorded[#recorded + 1] = msg end
GuildOS.Print = function(_, msg) printed[#printed + 1] = msg end
GuildOS.IsOfficer = function() return true end

-- ── 1. Compat.IsSecret ──────────────────────────────────────────────────
issecretvalue = nil
check(Compat.IsSecret(secret()) == false, "without the Secret Values system nothing is secret")
issecretvalue = isSecret
check(Compat.IsSecret(secret()) == true, "a secret value is secret")
check(Compat.IsSecret("text", 3, nil) == false, "plain values and nil are not")
check(Compat.IsSecret("text", secret()) == true, "any secret among the arguments counts")
check(Compat.IsSecret(nil, nil, secret()) == true, "past nil arguments too")
check(Compat.IsSecret() == false, "no arguments is not secret")

-- ── 2. Compat.UnitIdentity ──────────────────────────────────────────────
local name, realm, class = Compat.UnitIdentity("raid1")
check(name == "Bob" and realm == "Forever" and class == "PRIEST", "a readable unit gives its name, realm and class file")
check(select("#", Compat.UnitIdentity(SECRET_UNIT)) == 0, "a restricted unit gives nothing")
check(pcall(Compat.UnitIdentity, secret()) and select("#", Compat.UnitIdentity(secret())) == 0,
  "a secret unit token (a restricted unit's tooltip) gives nothing, and raises nothing (#116)")
local oldClass = UnitClass
UnitClass = function(unit) if unit == "raid1" then return "Priest", secret() end return oldClass(unit) end
check(select("#", Compat.UnitIdentity("raid1")) == 0, "a secret class alone makes the unit unreadable")
UnitClass = oldClass
issecretvalue = nil
check(Compat.UnitIdentity("raid1") == "Bob", "on a client without the system it is UnitName and UnitClass")
issecretvalue = isSecret

-- ── 3. A secret never reaches the addon-message path ────────────────────
local sent = 0
C_ChatInfo = { SendAddonMessage = function() sent = sent + 1 end }
recorded = {}
Compat.SendAddonMessage("GuildOS", secret(), "GUILD")
check(sent == 0, "a secret text is not sent (SendAddonMessage refuses secret arguments)")
-- On the client a secret string's type is "string", so only the guard stands before #msg.text; the
-- fake is a table, which the type check would also refuse, so the reason is what proves the guard.
check(recorded[#recorded] and recorded[#recorded]:find("result secret", 1, true), "and it is recorded as secret")
Compat.SendAddonMessage("GuildOS", "hello", "GUILD", secret())
check(sent == 0, "a secret target is not sent either")
Compat.SendAddonMessage("GuildOS", "hello", "GUILD")
check(sent == 1, "a readable message still goes")

-- ── 4. Chat handlers return before a secret payload ─────────────────────
local function handlerOf(setup)
  local before = #frames
  setup()
  for i = #frames, before + 1, -1 do
    if frames[i].scripts.OnEvent then return frames[i].scripts.OnEvent end
  end
  error("no handler registered")
end
local function fires(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok and os.getenv("SV_DEBUG") then io.stderr:write(tostring(err), "\n") end
  return ok, err
end

GuildOS.db = {
  mentions = { enabled = true, guild = true, officer = true, ownName = true, watchWords = { "raid" }, sound = false, log = {} },
  noteCommand = { enabled = true },
  recruitScanner = { inbox = {} },
  recruitment = { autoInvite = { enabled = true, keyword = "inv" } },
  rosterLog = { entries = {} },
  banList = { entries = {} },
  members = {},
  settings = {},
}

GuildOS.isGuilded = true
function GetPlayerInfoByGUID(guid) if isSecret(guid) then error("secret value used") end end
local guildChat = handlerOf(function() GuildOS.GuildChat:Initialize() end)
recorded = {}
guildChat(nil, "CHAT_MSG_GUILD", secret(), secret())
guildChat(nil, "CHAT_MSG_GUILD", "boa noite", secret())
check(#GuildOS.GuildChat:Log() == 0 and #recorded == 0, "GuildChat: a secret line or sender is skipped, not raised on")
guildChat(nil, "CHAT_MSG_GUILD", "boa noite", "Bob-Forever", "", "", "", "", 0, 0, "", 0, 1, secret())
local kept = GuildOS.GuildChat:Log()[1]
check(kept and kept.m == "boa noite" and kept.c == nil and #recorded == 0,
      "GuildChat: a readable line is kept, and a secret GUID only costs the class")
GetPlayerInfoByGUID = nil

local mentions = handlerOf(function() GuildOS.Mentions:_SetupHook() end)
check(fires(mentions, nil, "CHAT_MSG_GUILD", secret(), secret()), "Mentions: a secret line and sender do not raise")
check(fires(mentions, nil, "CHAT_MSG_GUILD", "raid tonight", secret()), "Mentions: a secret sender alone does not raise")
local mentioned
GuildOS.Mentions._cd = {}  -- made by Initialize, which this test does not run
GuildOS.Mentions._Record = function(_, term, sender) mentioned = { term, sender } end
check(fires(mentions, nil, "CHAT_MSG_GUILD", "raid tonight", "Bob-Forever") and mentioned
      and mentioned[1] == "raid" and mentioned[2] == "Bob", "Mentions: a readable line still records the mention")

local note = handlerOf(function() GuildOS.NoteCommand:_SetupHook() end)
check(fires(note, nil, "CHAT_MSG_GUILD", secret(), secret()), "NoteCommand: a secret line does not raise")
check(fires(note, nil, "CHAT_MSG_GUILD", "!note main tank", secret()), "NoteCommand: a secret sender does not raise")
local parsed
GuildOS.NoteCommand._Parse = function(_, msg) parsed = msg; return nil end
check(fires(note, nil, "CHAT_MSG_GUILD", secret(), "Bob-Forever") and parsed == nil, "NoteCommand: a secret line is never parsed")
check(fires(note, nil, "CHAT_MSG_GUILD", "!note main tank", "Bob-Forever") and parsed == "!note main tank",
      "NoteCommand: a readable line is parsed as before")

local roster = handlerOf(function() GuildOS.RosterLog:_SetupDetection() end)
GuildOS.RosterLog._ready = true  -- after setup, which starts it unready
check(fires(roster, nil, "CHAT_MSG_SYSTEM", secret()), "RosterLog: a secret system line does not raise")
local logged
GuildOS.RosterLog._ParseSystem = function(_, msg) return { action = "join", target = msg } end
GuildOS.RosterLog.Add = function(_, evt) logged = evt end
check(fires(roster, nil, "CHAT_MSG_SYSTEM", "Bob has joined the guild.") and logged and logged.action == "join",
      "RosterLog: a readable system line is still logged")

GuildOS.RecruitScanner._contactCd = { Bob = true }
local scanner = handlerOf(function() GuildOS.RecruitScanner:_RegisterEvents() end)
check(fires(scanner, nil, "CHAT_MSG_WHISPER", "hi", secret()), "RecruitScanner: a secret whisperer does not raise")
check(#GuildOS.db.recruitScanner.inbox == 0, "RecruitScanner: and nothing unreadable lands in the inbox")
check(fires(scanner, nil, "CHAT_MSG_WHISPER", "hi there", "Bob-Forever"), "RecruitScanner: a readable whisper is handled")
check(#GuildOS.db.recruitScanner.inbox == 1, "RecruitScanner: and lands in the inbox as before")

local ban = handlerOf(function() GuildOS.BanList:_SetupDetection() end)
GuildOS.BanList._ready = true
check(fires(ban, nil, "CHAT_MSG_SYSTEM", secret()), "BanList: a secret join line does not raise")
check(fires(ban, nil, "CHAT_MSG_WHISPER", "hello", secret()), "BanList: a secret whisperer does not raise")
local alerted = 0
GuildOS.BanList.IsBanned = function() return true end
GuildOS.BanList.Get = function(_, n) return { name = n } end
GuildOS.BanList._Alert = function() alerted = alerted + 1 end
GuildOS.BanList._ParseJoin = function() return "Bob" end
check(fires(ban, nil, "CHAT_MSG_SYSTEM", "Bob has joined the guild.") and alerted == 1, "BanList: a readable join still alerts")
check(fires(ban, nil, "CHAT_MSG_WHISPER", "hello", "Bob-Forever") and alerted == 2, "BanList: a readable whisper still alerts")

-- Its unit tooltip, on every mouseover: a restricted unit's tooltip hands over a secret token (#116).
local hooks = {}
GameTooltip = { HasScript = function() return true end, HookScript = function(_, s, fn) hooks[s] = fn end }
GuildOS.BanList:_SetupDetection()
local function tooltip(name, unit)
  local tt = { lines = 0 }
  function tt:GetUnit() return name, unit end
  function tt:AddLine() self.lines = self.lines + 1 end
  function tt:Show() end
  return tt
end
local tt = tooltip(secret(), secret())
check(hooks.OnTooltipSetUnit and fires(hooks.OnTooltipSetUnit, tt) and tt.lines == 0,
  "BanList: the tooltip of a unit whose token is secret does not raise, and adds nothing")
tt = tooltip("Bob", "raid1")
check(fires(hooks.OnTooltipSetUnit, tt) and tt.lines == 1, "BanList: a banned player's readable tooltip is still flagged")

local welcome = handlerOf(function() GuildOS.Recruitment:RegisterWelcomeEvent() end)
GuildOS.Recruitment._rosterReady = true
check(fires(welcome, nil, "CHAT_MSG_SYSTEM", secret()), "Recruitment welcome: a secret system line does not raise")
local joined
GuildOS.RecruitEngagement = { RecordJoin = function(_, who) joined = who end }
GuildOS.db.recruitment.welcomeEnabled = false
check(fires(welcome, nil, "CHAT_MSG_SYSTEM", "Bob has joined the guild.") and joined == "Bob",
      "Recruitment welcome: a readable join is still credited")
local autoInvite = handlerOf(function() GuildOS.Recruitment:RegisterAutoInviteEvent() end)
check(fires(autoInvite, nil, "CHAT_MSG_WHISPER", secret(), secret()), "Recruitment auto-invite: a secret whisper does not raise")
local invited
-- Read as on Anniversary, the one client that lets an addon invite (#256): the point here is the secret.
local mayInvite = GuildOS.Compat.AddonMayInvite
GuildOS.Compat.AddonMayInvite = function() return true end
GuildOS.Recruitment._MatchKeyword = function() return true end
GuildOS.Recruitment._HandleKeywordWhisper = function(_, who) invited = who end
check(fires(autoInvite, nil, "CHAT_MSG_WHISPER", "inv pls", "Bob-Forever") and invited == "Bob",
      "Recruitment auto-invite: a readable whisper still invites")
GuildOS.Compat.AddonMayInvite = mayInvite

local LootMaster = GuildOS.LootMaster
LootMaster.listeningForRolls, LootMaster.activeLoot = true, { itemId = 1 }
LootMaster.rollFormat = "%s rolls %d (%d-%d)"
check(fires(function() LootMaster:OnSystemMessage(secret()) end), "LootMaster: a secret roll line does not raise")
local rolled
local realProcess = LootMaster.ProcessSystemRoll
LootMaster.ProcessSystemRoll = function(_, msg) rolled = msg end
check(fires(function() LootMaster:OnSystemMessage("Bob rolls 55 (1-100)") end) and rolled == "Bob rolls 55 (1-100)",
      "LootMaster: a readable roll line is still processed")
LootMaster.ProcessSystemRoll = realProcess

-- A roll that cannot be read is said, once a roll and only during one (issue #48).
local function told()
  local n = 0
  for _, m in ipairs(printed) do if m:find("rolls are not being read", 1, true) then n = n + 1 end end
  return n
end
local before = told()
LootMaster:StartListeningForRolls()
LootMaster:OnSystemMessage(secret())
LootMaster:OnSystemMessage(secret())
check(told() == before + 1, "LootMaster: the master looter is told when a roll line is hidden, once")
LootMaster:StopListeningForRolls()
LootMaster:OnSystemMessage(secret())
check(told() == before + 1, "LootMaster: and nothing is said with no roll open")
LootMaster:StartListeningForRolls()
LootMaster:OnSystemMessage(secret())
check(told() == before + 2, "LootMaster: the next roll is told again")

-- A word in a language with no spaces around it (issue #106).
local realLocale = GetLocale
for _, lang in ipairs({ "zhCN", "zhTW", "koKR" }) do
  GetLocale = function() return lang end
  check(GuildOS.Mentions:_Match("철수님 안녕", "철수", {}, true) == "철수", lang .. ": a name with a particle glued to it is a mention")
  check(GuildOS.Mentions:_Match("大家好小明你好", "小明", {}, true) == "小明", lang .. ": and so is one with no spaces around it")
  check(GuildOS.Mentions:_Match("안녕 ...", "...", {}, true) == nil, lang .. ": punctuation is still no word")
  check(GuildOS.Mentions:_Match("planning tonight", "Ann", {}, true) == nil, lang .. ": a Latin name keeps its edges")
  check(GuildOS.Mentions:_Match("mc - run tonight", "x", { "mc-run" }, false) == "mc-run", lang .. ": and a Latin phrase its spacing")
end
GetLocale = function() return "enUS" end
check(GuildOS.Mentions:_Match("Bobby says hi", "Bob", {}, true) == nil, "enUS: a word is still a whole word")
GetLocale = realLocale

-- Who rolled, on a client with surnames (issue #48): neither the line's shape nor the unit's is known.
local W = function(...) return LootMaster:WholeRollerName(...) end
check(W("Chehul Costa", "Chehul", "Costa") == "Chehul Costa", "a roll: the surname in UnitName's second slot")
check(W("Chehul Costa", "Chehul Costa") == "Chehul Costa", "a roll: the surname joined")
check(W("Chehul Costa", "Chehul") == "Chehul Costa", "a roll: UnitName with no surname")
check(W("Chehul", "Chehul", "Costa") == "Chehul Costa", "a roll: a line with no surname takes the unit's whole name")
check(W("Chehul", "Chehul Costa") == "Chehul Costa", "a roll: and from a unit with it joined")
check(W("Chehul Silva", "Chehul", "Costa") == nil, "a roll: two surnames that differ are two people")
check(W("Ana", "Chehul", "Costa") == nil, "a roll: and so are two first names")

local realRegister, registered = LootMaster.RegisterRoll, nil
LootMaster.RegisterRoll = function(_, name, kind, roll) registered = { name, kind, roll } end
local function rollLine(line)
  registered = nil
  LootMaster:ProcessSystemRoll(line)
  return registered
end
local realHas, realUnitName = GuildOS.Client.has.surnames, UnitName
GuildOS.Client.has.surnames = true
function UnitFullName() return "Ana", "Silva" end
UnitName = function(unit) if unit == "raid1" then return "Chehul", "Costa" end return realUnitName(unit) end
local r = rollLine("Chehul Costa rolls 57 (1-100)")
check(r and r[1] == "Chehul Costa" and r[2] == "MS" and r[3] == 57, "a roll: the whole name counts as somebody in the raid")
r = rollLine("Chehul rolls 12 (1-99)")
check(r and r[1] == "Chehul Costa" and r[2] == "OS", "a roll: and a first name is filed under the whole one")
check(rollLine("Chehul Silva rolls 57 (1-100)") == nil, "a roll: a stranger with the same first name and another surname does not")
LootMaster.restrictedRollers = { ["chehul costa"] = true }
check(rollLine("Chehul rolls 40 (1-100)") ~= nil, "a roll: a tie takes the first name of the one who tied")
LootMaster.restrictedRollers = { ["ana"] = true }
check(rollLine("Chehul Costa rolls 40 (1-100)") == nil, "a roll: and refuses anybody else")
LootMaster.restrictedRollers = nil
GuildOS.Client.has.surnames = realHas
UnitFullName = nil
UnitName = function(unit) if unit == "raid1" then return "Bob", "Forever" end return realUnitName(unit) end
r = rollLine("Bob rolls 57 (1-100)")
check(r and r[1] == "Bob", "a roll: a client without surnames reads as ever")
check(rollLine("Bob Forever rolls 57 (1-100)") == nil, "a roll: and takes no second slot for a surname")
UnitName = realUnitName
LootMaster.RegisterRoll = realRegister

-- Where the name goes next: the master looter's candidates may not carry the surname (issue #48).
GuildOS.Client.has.surnames = true
function UnitFullName() return "Ana", "Silva" end
local realIsML = LootMaster.IsMasterLooter
LootMaster.IsMasterLooter = function() return true end
LootMaster.lootWindowOpen, LootMaster.pendingTrades = true, {}
LootMaster.activeLoot = { itemId = 1, link = "item:1", slot = 1 }
local gave
function GetMasterLootCandidate(_, i) if i == 1 then return "Chehul" end end
function GiveMasterLoot() gave = true end
LootMaster:AwardLoot("Chehul Costa", true)
check(gave and #LootMaster.pendingTrades == 0, "a roll: the whole name finds a candidate with the first one")
gave = nil
LootMaster.lootWindowOpen, LootMaster.activeLoot = true, { itemId = 1, link = "item:1", slot = 1 }
function GetMasterLootCandidate(_, i) if i == 1 then return "Chehul Silva" end end
LootMaster:AwardLoot("Chehul Costa", true)
check(not gave and #LootMaster.pendingTrades == 0, "a roll: and not somebody else's with the same first name: refused, never a trade for an item still on the corpse (audit L2)")
-- An item does not come back: a first name alone gives it only when it can be nobody else's.
local function awardTo(winner, list)
  gave = nil
  LootMaster.lootWindowOpen, LootMaster.activeLoot, LootMaster.pendingTrades = true, { itemId = 1, link = "item:1", slot = 1 }, {}
  function GetMasterLootCandidate(_, i) return list[i] end
  function GiveMasterLoot(_, i) gave = i end
  LootMaster:AwardLoot(winner, true)
  return gave, #LootMaster.pendingTrades
end
local slot, queued = awardTo("Ana Souza", { "Ana", "Bob", "Ana" })
check(slot == nil and queued == 1, "a roll: two candidates with the winner's first name go to the trade")
slot, queued = awardTo("Ana", { "Ana Silva", "Ana Souza" })
check(slot == nil and queued == 1, "a roll: and so does a winner read by first name among two")
slot, queued = awardTo("Ana Souza", { "Ana", "Ana Souza" })
check(slot == 2 and queued == 0, "a roll: the exact name wins over a first name before it")

-- Audit L1/L2: only the item rolled is given, and the award is written once the item really left the corpse.
do
  local corpse = { "item:2", "item:1" }
  function GetNumLootItems() return #corpse end
  function GetLootSlotLink(i) return corpse[i] end
  function GetMasterLootCandidate(_, i) if i == 1 then return "Ana" end end
  local gaveSlot
  function GiveMasterLoot(sl) gaveSlot = sl; corpse[sl] = nil end   -- this stub clears at once
  LootMaster.pendingTrades, LootMaster.pendingGive = {}, nil
  LootMaster.lootWindowOpen, LootMaster.activeLoot = true, { itemId = 1, link = "item:1", slot = 1 }
  LootMaster:AwardLoot("Ana", true)
  check(gaveSlot == 2 and LootMaster.activeLoot == nil, "L1: a corpse renumbered: the item is found in the slot that holds it")
  corpse = { "item:7" }; gaveSlot = nil
  LootMaster.lootWindowOpen, LootMaster.activeLoot = true, { itemId = 1, link = "item:1", slot = 1 }
  LootMaster:AwardLoot("Ana", true)
  check(gaveSlot == nil and #LootMaster.pendingTrades == 0 and LootMaster.activeLoot ~= nil,
    "L1: another corpse open: nothing given, nothing queued, the roll kept")
  -- In the game the slot clears a moment later, or never (full bags).
  corpse = { "item:1" }
  function GiveMasterLoot(sl) gaveSlot = sl end
  local afters = {}
  local realAfter = GuildOS.Compat.After
  GuildOS.Compat.After = function(_, fn) afters[#afters + 1] = fn end
  local recorded = 0
  local realRecord = LootMaster.RecordAward
  LootMaster.RecordAward = function(self, ...) recorded = recorded + 1; return realRecord(self, ...) end
  LootMaster.lootWindowOpen, LootMaster.activeLoot = true, { itemId = 1, link = "item:1", slot = 1 }
  LootMaster:AwardLoot("Ana", true)
  check(gaveSlot == 1 and recorded == 0 and LootMaster.pendingGive ~= nil, "L2: given, but nothing written until the slot clears")
  LootMaster:AwardLoot("Ana", true)
  check(recorded == 0, "L2: a second click meanwhile gives nothing more")
  LootMaster:OnLootSlotCleared(1)
  check(recorded == 1 and LootMaster.pendingGive == nil and LootMaster.activeLoot == nil, "L2: the slot clears: the award is written")
  LootMaster.activeLoot = { itemId = 1, link = "item:1", slot = 1 }
  afters = {}
  LootMaster:AwardLoot("Ana", true)
  for _, fn in ipairs(afters) do fn() end
  check(recorded == 1 and LootMaster.pendingGive ~= nil and LootMaster.pendingGive.late and LootMaster.activeLoot ~= nil,
    "L2: still on the corpse after 5 s: nothing written yet, the master looter told, the wait goes on (launch blocker 4)")
  LootMaster:OnLootClosed()
  check(recorded == 1 and LootMaster.pendingGive == nil and LootMaster.activeLoot ~= nil,
    "L2: the item never left (full bags) before the window closed: nothing written, the roll still there to award again")
  LootMaster.lootWindowOpen = true
  -- L2: the roll cancelled while the item was on its way: still recorded, for the item given.
  local realPrint = GuildOS.Print
  local printed = {}
  GuildOS.Print = function(_, m) printed[#printed + 1] = m end
  LootMaster.activeLoot = { itemId = 1, link = "item:1", slot = 1 }
  LootMaster:AwardLoot("Ana", true)
  LootMaster.activeLoot = nil
  LootMaster:OnLootSlotCleared(1)
  check(recorded == 2 and LootMaster.pendingGive == nil and LootMaster.activeLoot == nil,
    "L2: activeLoot changed meanwhile: the captured item's award is still written")
  -- L2: while it is on its way no other item becomes the active one.
  LootMaster.activeLoot = { itemId = 1, link = "item:1", slot = 1 }
  LootMaster:AwardLoot("Ana", true)
  local held = LootMaster.activeLoot
  printed = {}
  check(LootMaster:SetActiveLoot("item:9", 2, 9) == false and LootMaster.activeLoot == held and #printed == 1,
    "L2: SetActiveLoot refused while an item is on its way")
  local realInRaid = IsInRaid
  IsInRaid = function() return true end
  LootMaster:AnnounceItem("item:9", 2)
  IsInRaid = realInRaid
  check(LootMaster.activeLoot == held, "L2: and so is AnnounceItem")
  -- L2: the loot window closes before the slot clears: nothing recorded, the officer told.
  printed = {}
  LootMaster:OnLootClosed()
  check(LootMaster.pendingGive == nil and recorded == 2 and #printed == 1 and printed[1]:find("item:1", 1, true),
    "L2: the loot window closed: pendingGive cleared, delivery unconfirmed, nothing recorded")
  GuildOS.Print = realPrint
  LootMaster.lootWindowOpen = true
  -- L12: a second copy of an item given still on the corpse is not "awarded".
  LootMaster.lootShownAt = 0
  local realNight = LootMaster.NightAwards
  LootMaster.NightAwards = function() return { { link = "item:1", player = "Ana", timestamp = 1 } } end
  LootMaster.activeLoot = nil
  check(LootMaster:ItemState({ link = "item:1", slot = 1 }) ~= "awarded", "L12: a copy still on the corpse is not shown as given")
  LootMaster.NightAwards, LootMaster.RecordAward, GuildOS.Compat.After = realNight, realRecord, realAfter
  GetNumLootItems, GetLootSlotLink = nil, nil
end
GetMasterLootCandidate, GiveMasterLoot, UnitFullName = nil, nil, nil
LootMaster.pendingTrades, LootMaster.lootWindowOpen = {}, nil
LootMaster.IsMasterLooter = realIsML
LootMaster.activeLoot = { itemId = 1 }
GuildOS.Client.has.surnames = realHas

-- ── 5. Group units: the unreadable member is skipped, the rest kept ─────
local RaidTracker = GuildOS.RaidTracker
RaidTracker.currentRaid = { players = {}, snapshots = {} }
RaidTracker.CheckPlayerConsumes = function() return nil end
RaidTracker.BroadcastRaidData = function() end
check(fires(function() RaidTracker:TakeSnapshot("test") end), "RaidTracker: a snapshot with a restricted member does not raise")
local keys = 0
for _ in pairs(RaidTracker.currentRaid.players) do keys = keys + 1 end
check(keys == 2 and RaidTracker.currentRaid.players[GuildOS:GetPlayerKey("Bob", "Forever")]
      and RaidTracker.currentRaid.players[GuildOS:GetPlayerKey("Ana")],
      "RaidTracker: the readable member and the player are recorded, and the restricted one is not")

local SoftRes = GuildOS.SoftRes
SoftRes.GetReserves = function() return { { name = "Bob" } } end
check(fires(function() SoftRes:GetReservesForDisplay(1) end), "SoftRes: reserves with a restricted member in the raid do not raise")

-- A trade: the pending item's player is compared with who the trade is with. Lua 5.1 never calls
-- __eq across types, so this fake cannot make that comparison raise the way the client does; what
-- it proves is that a secret name returns before anything reaches the print that would show it.
LootMaster.pendingTrades = { { player = "Bob", itemId = 1, link = "[Hood]" } }
local bagsWere, numSlots, slotInfo, pickup = GuildOS.Compat.BagIDs, GuildOS.Compat.GetContainerNumSlots, GuildOS.Compat.GetContainerItemInfo, GuildOS.Compat.PickupContainerItem
local inTrade = 0
GuildOS.Compat.BagIDs = function() return { 0 } end
GuildOS.Compat.GetContainerNumSlots = function() return 1 end
GuildOS.Compat.GetContainerItemInfo = function() return { itemID = 1, hyperlink = "item:1" } end
GuildOS.Compat.PickupContainerItem = function() end
GuildOS.Compat.ClickTradeButton = function() inTrade = inTrade + 1 end
function GetTradePlayerItemLink() end
LootMaster.pendingTrades[1].link = "item:1"
local oldName = UnitName
UnitName = function(unit) if unit == "NPC" then return secret() end return oldName(unit) end
printed = {}
check(fires(function() LootMaster:OnTradeShow() end), "LootMaster: a trade with a secret name returns quietly")
check(inTrade == 0 and #printed == 0, "LootMaster: and adds nothing to the trade")
UnitName = function(unit) if unit == "NPC" then return "Bob" end return oldName(unit) end
check(fires(function() LootMaster:OnTradeShow() end), "LootMaster: a trade with a readable name still runs")
check(inTrade == 1, "LootMaster: and adds the pending item as before")
GuildOS.Compat.BagIDs, GuildOS.Compat.GetContainerNumSlots, GuildOS.Compat.GetContainerItemInfo, GuildOS.Compat.PickupContainerItem = bagsWere, numSlots, slotInfo, pickup
UnitName = oldName

-- ── 6. Own stats: a restricted stat is left out ─────────────────────────
function UnitHealthMax() return secret() end
function UnitPowerMax() return 3000 end
function UnitStat(_, i) if i == 3 then return secret() end return 50 + i end
local ok, stats = pcall(function() return GuildOS.DataCollector:CollectStats() end)
check(ok, "CollectStats: restricted stats do not raise")
check(stats.health == nil and stats.stamina == nil, "CollectStats: the restricted ones are left out")
check(stats.mana == 3000 and stats.strength == 51 and stats.spirit == 55, "CollectStats: the readable ones are kept")
issecretvalue = nil
function UnitHealthMax() return 4000 end
function UnitStat(_, i) return 50 + i end
stats = GuildOS.DataCollector:CollectStats()
check(stats.health == 4000 and stats.stamina == 53, "CollectStats: on a client without the system every stat is read")
issecretvalue = isSecret

print("secret-values: " .. checks .. " checks passed")
