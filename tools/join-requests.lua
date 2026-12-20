-- The join request, from both sides (specs/071-o-recrutamento in guildos-web, Tasks B4 and B5), run
-- against the real Core, Compat, Utils, LibDeflate, CompanionExport, CompanionImport, GuildFinder and
-- JoinRequests, under a stubbed client. Nothing of it goes through the game: ChehulNet is gone from GuildOS.
--
-- From the guildless side: a request is saved here and nothing is whispered; it needs the site's slug; three
-- open at most, once per guild; fourteen days and it expires; joining a guild clears the queue; the open ones
-- go to GuildOSDB.recruitOutboxWire as a GOSOUTB1 on logout, for the companion to take to the site.
--
-- From the guild's side: the rows are the site's (GOSGILD1.joinRequests), one per person; an officer decides
-- once and the decision goes back up with the export; Invite is live for any open row and only from a click,
-- and the game's own line closes it; text from the site is inert, one line and cut by character; and
-- joinRequests is an optional field of the export that can fail alone.
--
--   luajit -e 'ADDON="."' tools/join-requests.lua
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

local HOUR, DAY = 3600, 86400
local NOW = 1793750400 + 20 * DAY
local GUILD, officer, canInvite = nil, false, true
local whispers, guildMsgs, invites, banned = {}, {}, {}, {}
local frames, tickers = {}, {}

local printed = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, line) printed[#printed + 1] = line end }
local function said(text)
  for _, line in ipairs(printed) do
    if line:find(text, 1, true) then return true end
  end
  return false
end
-- A frame that remembers the events it asked for and the scripts it was given, so a test can fire them.
function CreateFrame()
  local f = { events = {}, scripts = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:SetScript(name, fn) self.scripts[name] = fn end
  frames[#frames + 1] = f
  return f
end
local function fire(event, ...)
  for _, f in ipairs(frames) do
    if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end
function hooksecurefunc() end
function GetBuildInfo() return "1.60.1", "70245", "", 11500 end
WOW_PROJECT_ID = 99
function UnitFullName() return "Chehul", "Costa" end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
function GetRealmName() return "Normal" end
function GetNormalizedRealmName() return "Normal" end
function UnitName() return "Chehul" end
function UnitClass() return "Paladin", "PALADIN" end
function UnitLevel() return 12 end
function UnitFactionGroup() return "Horde" end
function GetLocale() return "enUS" end
function GetCurrentRegion() return 1 end
function GetServerTime() return NOW end
function GetTime() return 1 end
date, time = os.date, os.time
function IsInGuild() return GUILD ~= nil end
function GetGuildInfo() return GUILD, "Rank", 0 end
local roster = {}
function GetNumGuildMembers() return #roster end
function GetGuildRosterInfo(i) local m = roster[i]; if m then return m[1], "Rank", m[2] end end
ERR_GUILD_INVITE_S = "You have invited %s to join your guild."
local specRole
C_SpecializationInfo = {
  GetSpecialization = function() return specRole and 1 or nil end,
  GetSpecializationInfo = function() return 73, "Protection", "", "", specRole end,
}
function IsInInstance() return false end
function CanGuildInvite() return canInvite end
function GuildInvite(name) invites[#invites + 1] = name end
function SendChatMessage() error("nothing here may reach a public channel") end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function tContains(t, v) for _, x in ipairs(t) do if x == v then return true end end return false end
function strsplit(delim, s)
  local out, from = {}, 1
  while true do
    local at = s:find(delim, from, true)
    if not at then out[#out + 1] = s:sub(from); break end
    out[#out + 1] = s:sub(from, at - 1)
    from = at + 1
  end
  return unpack(out)
end
C_Timer = {
  After = function() end,
  NewTicker = function(interval, fn) tickers[#tickers + 1] = { interval = interval, fn = fn }; return { Cancel = function() end } end,
}
Enum = { SendAddonMessageResult = {} }
local registry = {}
LibStub = setmetatable({
  NewLibrary = function(_, name) registry[name] = registry[name] or {}; return registry[name] end,
  GetLibrary = function(_, name) return registry[name] end,
  minor = 1,
}, { __call = function(_, name) return registry[name] end })
GuildOSDB = {}

-- Any addon message at all is recorded: a join request sends none.
C_ChatInfo = {
  RegisterAddonMessagePrefix = function() return true end,
  SendAddonMessage = function(prefix, payload, dist, target)
    if dist == "WHISPER" then whispers[#whispers + 1] = { payload = payload, target = target }
    else guildMsgs[#guildMsgs + 1] = payload end
    return true
  end,
}

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Libs/LibDeflate.lua")
dofile(ADDON .. "/Modules/CompanionExport.lua")
dofile(ADDON .. "/Modules/CompanionImport.lua")
dofile(ADDON .. "/Modules/GuildFinder.lua")
dofile(ADDON .. "/Modules/JoinRequests.lua")
local onDb = true
function GuildOS:IsOfficer() return officer end
function GuildOS:IsOnGuildDB() return GUILD ~= nil and onDb end
GuildOS.BanList = { IsBanned = function(_, name) return banned[name] end }

local JR, Import, Companion = GuildOS.JoinRequests, GuildOS.CompanionImport, GuildOS.Companion
-- The module's invite, on a client that lets an addon invite. None that runs it does today (#256): its
-- button is hidden there (tools/guild-finder.lua), and what it would say instead is checked below.
local sayInvite = GuildOS.Compat.GuildInvite
GuildOS.Compat.GuildInvite = function(name) GuildInvite(name); return true end
local errors = {}
GuildOS.RecordError = function(_, msg) errors[#errors + 1] = msg end
local LibDeflate = LibStub("GuildOS-LibDeflate")

local function reset()
  GuildOSDB = {}
  GuildOS.db = { settings = { companion = true }, profile = { prefRoles = { HEALER = true } } }
  GUILD, officer, canInvite = nil, false, true
  whispers, guildMsgs, invites, banned, printed = {}, {}, {}, {}, {}
  NOW = 1793750400 + 20 * DAY
  GuildOSInbox = nil
  onDb, specRole = true, nil
  roster = { { "Ana Lima", 0 }, { "Chehul Costa", 1 }, { "Bruno Reis", 5 }, { "Eve Costa", 4 } }
  Import._blockRaw, Import._blockData = nil, nil
end

local function utf8ok(s)
  local i = 1
  while i <= #s do
    local b = s:byte(i)
    local n = b < 0x80 and 1 or (b >= 0xC2 and b < 0xE0) and 2 or (b >= 0xE0 and b < 0xF0) and 3 or (b >= 0xF0 and b < 0xF5) and 4 or nil
    if not n or i + n - 1 > #s then return false end
    for k = 1, n - 1 do
      local c = s:byte(i + k)
      if c < 0x80 or c > 0xBF then return false end
    end
    i = i + n
  end
  return true
end

local ASHEN = { n = "Ashen Vow", u = "ashen-vow", ct = { "Bia Reis", "Caio Dias" }, f = "H", w = "normal:us" }
local function adNamed(n) return { n = n, u = n:lower():gsub("%s", "-"), ct = { "Dora Lima" } } end
local function nothingSent() return #whispers == 0 and #guildMsgs == 0 end

-- ── The interface the rest relies on ────────────────────────────────────
reset()
JR:Initialize()
check(JR and JR.Send and JR.Outbox and JR.Status and JR.ForExport and JR.Decide and JR.Refresh
  and JR.OpenCount and JR.List and JR.Invite and JR.CanInvite, "the module has the interface the plan names")
check(JR.OnCRQ == nil and JR.OnCRA == nil and JR.Deliver == nil and JR.Tick == nil and JR.CanReach == nil,
  "and nothing of the in-game delivery ChehulNet carried")
check(#tickers == 0, "no timer repeats anything")
check(_G.ChehulMesh == nil and _G.ChehulNet == nil and GuildOS.ChehulGossip == nil, "no mesh, no gossip")

-- ── B4: a request is saved for the companion ────────────────────────────
local req, why = JR:Send(ASHEN, "Jogo toda noite")
check(req and req.id and req.id:match("^%w%w%w%w%w%w%w%w%w%w$"), "a request has a ten-character alphanumeric id: " .. tostring(why))
check(req.character == "Chehul Costa" and req.class == "PALADIN" and req.level == 12 and req.role == "HEALER", "it carries who asks")
check(#JR:Outbox() == 1 and JR:Outbox()[1].id == req.id, "and is saved")
check(nothingSent(), "nothing goes out in the game")
check(JR:Status(req.id) == "stored", "the screen says it is kept here")
check(JR:Status("ZZZZZZZZZZ") == nil, "a request I never made has no state")
check(req.note == "Jogo toda noite", "with its note")
check(JR:Send(ASHEN) == nil and select(2, JR:Send(ASHEN)) == "already", "one per guild")

-- the site's slug is the way to the guild
reset()
check(JR:Send(nil) == nil and select(2, JR:Send({ u = "x" })) == "no-ad", "an ad with no name is refused, with a reason")
check(select(2, JR:Send({ n = "Old Guild" })) == "no-ad" and #JR:Outbox() == 0,
  "and so is one with no slug: the site could not tell whose guild it is")

-- three open at most
reset()
check(JR:Send(adNamed("One")) and JR:Send(adNamed("Two")) and JR:Send(adNamed("Three")), "three open requests are fine")
local fourth, reason = JR:Send(adNamed("Four"))
check(fourth == nil and reason == "too-many", "the fourth is refused")
local again, reason2 = JR:Send(adNamed("One"))
check(again == nil and reason2 == "already", "and so is a second to the same guild")

-- text the player typed, and a long one
reset()
req = JR:Send(ASHEN, "a|cffff0000b\nc" .. string.rep("公会", 100))
check(not req.note:find("|", 1, true) and not req.note:find("%c") and utf8ok(req.note) and GuildOS:Utf8Len(req.note) == 120, "a note is inert, one line and 120 characters")
reset()
check(JR:Send(ASHEN).note == nil, "a request with no note has none")

-- fourteen days
reset()
req = JR:Send(ASHEN)
NOW = NOW + 14 * DAY + 1
check(JR:Status(req.id) == "expired", "after fourteen days it is expired")
check(JR:Send(ASHEN) ~= nil, "and the guild can be asked again")
reset()
JR:Send(adNamed("One")); JR:Send(adNamed("Two")); JR:Send(adNamed("Three"))
NOW = NOW + 14 * DAY + 1
check(JR:Send(adNamed("Four")) ~= nil, "an expired one makes room")

-- joining a guild clears the queue
reset()
JR:Send(ASHEN)
GUILD = "Ashen Vow"
fire("PLAYER_GUILD_UPDATE")
check(#JR:Outbox() == 0, "entering a guild clears the queue")
check(JR:Send(ASHEN) == nil, "and a character in a guild asks nobody")

-- the queue for the companion
reset()
req = JR:Send(ASHEN, "Jogo toda noite")
JR:Send(adNamed("Two"))
fire("PLAYER_LOGOUT")
local wire = GuildOSDB.recruitOutboxWire
check(type(wire) == "string" and wire:sub(1, 9) == "GOSOUTB1:", "the queue is written on logout as a GOSOUTB1")
local function decode(text)
  local body = LibDeflate:DecompressDeflate(LibDeflate:DecodeForPrint(text:sub(10)))
  return GuildOS.JsonDecode(body)
end
local out = decode(wire)
check(out.fmt == "GOSOUTB1" and out.v == 1 and #out.requests == 2, "it decodes to the contract's payload")
local first
for _, r in ipairs(out.requests) do if r.id == req.id then first = r end end
check(first and first.slug == "ashen-vow" and first.character == "Chehul Costa" and first.class == "PALADIN" and first.level == 12
  and first.role == "HEALER" and first.note == "Jogo toda noite" and first.at == NOW, "with each request as the contract says")
NOW = NOW + 14 * DAY + 1
fire("PLAYER_LOGOUT")
check(GuildOSDB.recruitOutboxWire == nil, "with nothing open there is no string")
check(nothingSent(), "and nothing ever went out in the game")

-- M6: the role comes from the spec when nothing was chosen.
reset(); GuildOS.db.profile = { prefRoles = {} }
check(JR:Me().role == nil, "no choice and no spec: absent")
specRole = "TANK"
check(JR:Me().role == "TANK", "the spec's role fills it in")
specRole = "DAMAGER"
check(JR:Me().role == "DPS", "a damage spec is DPS")
GuildOS.db.profile = { prefRoles = { HEALER = true } }
check(JR:Me().role == "HEALER", "a chosen role wins")

-- ── B5: the guild's side, from the site's block ─────────────────────────
local function block(requests)
  local json = Companion.EncodeJson({ fmt = "GOSGILD1", v = 1, guild = "Ashen Vow", at = NOW - 60, joinRequests = requests })
  return "GOSGILD1:" .. LibDeflate:EncodeForPrint(LibDeflate:CompressDeflate(json))
end
local function find(id)
  for _, r in ipairs(JR:List()) do if r.id == id then return r end end
end
local UUID = "550e8400-e29b-41d4-a716-446655440000"
-- Rows as the site sends them: { id, character, ... } with source "site" and status "open" unless said.
local function siteRows(list)
  local rows = {}
  for i, r in ipairs(list) do
    rows[i] = { id = r.id, character = r.character or "Davi Rocha", class = r.class, level = r.level, role = r.role,
      note = r.note, source = r.source or "site", status = r.status or "open", at = r.at or (NOW - 60) }
  end
  Import._blockRaw, Import._blockData = nil, nil
  GuildOSInbox = { block(rows) }
  JR:Refresh()
end

reset()
GUILD, officer = "Ashen Vow", true
GuildOSInbox = { block({
  { id = UUID, character = "Davi Rocha", class = "MAGE", level = 14, role = "DPS", note = "Procuro", source = "site", status = "open", at = NOW - 3600 },
  { id = "gam1234567", character = "Marta Vilar", class = "WARRIOR", level = 9, role = "TANK", source = "addon", status = "open", at = NOW - 100 },
  { id = "siteOldBBB2", character = "Gone Away", source = "site", status = "declined", at = NOW - 9000 },
  { id = "siteDupCCC3", character = "Davi Rocha", source = "site", status = "open", at = NOW - 50 },
  { id = "siteBadDDD4", character = "|cffff0000Eve", class = "NOTACLASS", level = 14, role = "BARD", source = "site", status = "open", at = NOW - 20 },
}) }
local site = Import:SiteJoinRequests()
check(site and #site == 5 and site[1].id == UUID, "the block's requests are read")
JR:Refresh()
local davi = find(UUID)
check(davi and davi.source == "site" and davi.status == "open" and davi.character == "Davi Rocha" and davi.class == "MAGE" and davi.level == 14, "a request from the site becomes a row")
check(find("gam1234567") and find("gam1234567").source == "addon", "one made in the game comes the same way, and says so")
check(find("siteOldBBB2") == nil, "a closed request this client never had is not added")
check(find("siteDupCCC3") == nil, "a site request for somebody who already has one open is not a second row")
local eve = find("siteBadDDD4")
check(eve and not eve.character:find("|", 1, true) and eve.class == nil and eve.role == nil, "and what the site sent is cleaned the same way")
check(GuildOS.db.joinRequests and GuildOS.db.joinRequests[UUID], "kept in db.joinRequests by id")
local n = #JR:List()
JR:Refresh()
check(#JR:List() == n, "reading it again adds nothing")
Import._blockRaw, Import._blockData = nil, nil
GuildOSInbox = { block({ { id = "gam1234567", character = "Marta Vilar", source = "addon", status = "declined", at = NOW - 100 } }) }
JR:Refresh()
check(find("gam1234567").status == "declined" and find("gam1234567").decidedBy == "Discord", "a decision made in Discord closes the row here")
check(nothingSent(), "and none of it says anything in the game")

-- text from the site
reset()
GUILD = "Ashen Vow"
siteRows({ { id = "han1234567", character = "Marta" .. string.rep("公", 60), note = string.rep("公会招募", 60) },
           { id = "ctl1234567", character = "Bad\nName", note = "one\r\ntwo\ttab" } })
local hanRow, ctl = find("han1234567"), find("ctl1234567")
check(hanRow and GuildOS:Utf8Len(hanRow.note) == 120 and utf8ok(hanRow.note) and utf8ok(hanRow.character) and GuildOS:Utf8Len(hanRow.character) <= 48,
  "a name and a note are cut by character")
check(ctl and not ctl.character:find("%c") and not ctl.note:find("%c"), "and carry no line break")

-- decisions
reset()
GUILD, officer = "Ashen Vow", true
siteRows({ { id = UUID } })
check(JR:Decide(UUID, "declined") == true, "an officer declines")
local d = find(UUID)
check(d.status == "declined" and d.decidedBy == "Chehul Costa", "the row is closed, and says by whom")
check(nothingSent(), "nothing goes out in the game: the export tells the site")
check(JR:Decide(UUID, "invited") == false and find(UUID).status == "declined", "the first decision wins")
check(said("This request is already closed."), "and the second says why")
check(JR:Decide("nope", "declined") == false and JR:Decide(UUID, "joined") == false, "an unknown id or a state that is not a decision does nothing")
check(JR:ForExport()[1].status == "declined", "decisions about site requests go back up")

-- Invite: a click, an open row, a right to invite
reset()
GUILD, officer = "Ashen Vow", true
siteRows({ { id = UUID, character = "Marta Vilar" } })
check(JR:CanInvite(UUID) == true, "an open request can be invited")
NOW = NOW + 3 * DAY
check(JR:CanInvite(UUID) == true, "even when nobody has heard from the player in days: the game says if they are gone")
canInvite = false
check(JR:CanInvite(UUID) == false and JR:Invite(UUID) == false and #invites == 0, "without the right to invite nothing is invited")
canInvite = true
check(JR:Invite(UUID) == true and invites[1] == "Marta Vilar", "Invite hands the game the name as it was given")
check(find(UUID).status == "open", "and the row stays open until the game says the invite went (I3)")
fire("CHAT_MSG_SYSTEM", "You have invited Marta Vilar to join your guild.")
check(find(UUID).status == "invited", "the game's line closes it")
check(JR:Invite(UUID) == false and #invites == 1, "once")
check(JR:CanInvite("nope") == false, "an unknown request is not invitable")
printed = {}
check(sayInvite("Marta Vilar") == false and #invites == 1 and said("Type /ginvite Marta Vilar to invite them."),
  "off Anniversary nothing is invited: the /ginvite line is said instead (#256)")

-- I3: Invite closes the row only when the game says the invite went.
reset(); GUILD, officer = "Ashen Vow", true
siteRows({ { id = UUID, character = "Marta Vilar" } })
JR:Invite(UUID)
NOW = NOW + 30
fire("CHAT_MSG_SYSTEM", "You have invited Marta Vilar to join your guild.")
check(find(UUID).status == "open", "a confirmation that comes late closes nothing")
check(JR:Invite(UUID) == true and #invites == 2, "and the officer can try again")
fire("CHAT_MSG_SYSTEM", "You have invited Somebody Else to join your guild.")
check(find(UUID).status == "open", "a confirmation for another name closes nothing")
issecretvalue = function(v) return v == "SECRET" end
fire("CHAT_MSG_SYSTEM", "SECRET")
issecretvalue = nil
check(find(UUID).status == "open", "nor does a line the client keeps secret")
fire("CHAT_MSG_SYSTEM", "You have invited Marta Vilar to join your guild.")
check(find(UUID).status == "invited", "the right line, in time, does")

-- The invite's confirmation names the same person, whole.
reset(); GUILD, officer = "Ashen Vow", true
siteRows({ { id = "pre2222222", character = "Ana Lima" } })
JR:Invite("pre2222222")
fire("CHAT_MSG_SYSTEM", "You have invited Ana to join your guild.")
check(find("pre2222222").status == "open", "'Ana' is not 'Ana Lima': nothing closes")
fire("CHAT_MSG_SYSTEM", "You have invited Ana-Lima to join your guild.")
check(find("pre2222222").status == "invited", "the hyphen is the same person")
reset(); GUILD, officer = "Ashen Vow", true
siteRows({ { id = "pre3333333", character = "Ana" } })
JR:Invite("pre3333333")
fire("CHAT_MSG_SYSTEM", "You have invited Ana-Gallywix to join your guild.")
check(find("pre3333333").status == "open", "a name with something after it is another person")
fire("CHAT_MSG_SYSTEM", "You have invited ana to join your guild.")
check(find("pre3333333").status == "invited", "case does not matter")

-- I4: on retail the realm travels with the name, and the invite takes it as the game wants it.
reset(); GUILD, officer = "Ashen Vow", true
GuildOS.Client.isRetail, GuildOS.Client.has.surnames = true, false
check(JR:Me().character:find("^Chehul%-"), "on retail the name asked with carries its realm: " .. JR:Me().character)
siteRows({ { id = "rt11111111", character = "Ana-Gallywix" }, { id = "rt22222222", character = "Ana-Normal" } })
check(find("rt11111111") and find("rt22222222"), "two Anas of different realms are two people")
JR:Invite("rt11111111"); JR:Invite("rt22222222")
check(invites[1] == "Ana-Gallywix" and invites[2] == "Ana", "the invite keeps a connected realm and drops this one's")
fire("CHAT_MSG_SYSTEM", "You have invited Ana-Normal to join your guild.")
check(find("rt11111111").status == "open", "retail: the same name on another realm is somebody else")
fire("CHAT_MSG_SYSTEM", "You have invited Ana-Gallywix to join your guild.")
check(find("rt11111111").status == "invited", "retail: name and realm both given and the same")
GuildOS.Client.isRetail, GuildOS.Client.has.surnames = false, true

-- Who can invite and is no officer: the invite goes, the row stays open, and the game's line says why.
reset(); GUILD, officer, canInvite = "Ashen Vow", false, true
siteRows({ { id = "rig1234567", character = "Marta Vilar" } })
check(JR:CanDecide() == false, "a member decides nothing")
check(JR:CanInvite("rig1234567") == true and JR:Invite("rig1234567") == true and #invites == 1, "but the game's right to invite is theirs")
fire("CHAT_MSG_SYSTEM", "You have invited Marta Vilar to join your guild.")
check(find("rig1234567").status == "open", "the row stays open")
check(said("Only an officer can close a request: this one stays open."), "and the reason is printed")
officer = true
printed = {}
check(JR:Decide("rig1234567", "declined") == true and #printed == 0, "an officer decides, and says nothing when it goes")
printed = {}
check(JR:Decide("rig1234567", "nonsense") == false and #printed == 0, "what is no decision is nobody's to hear about")
GUILD = nil
check(JR:CanDecide() == false, "with no guild nothing is decided")

-- bounded
reset()
GUILD, officer = "Ashen Vow", true
local fifty = {}
for i = 1, 50 do fifty[i] = { id = string.format("id%08d", i), character = "Player " .. i, at = NOW - 1000 + i } end
siteRows(fifty)
check(#JR:List() == 50, "fifty are kept")
for i = 1, 3 do JR:Decide(string.format("id%08d", i), "declined") end
siteRows({ { id = "id00000051", character = "Player 51" } })
check(#JR:List() == 50 and find("id00000051") and not find("id00000001"), "the 51st pushes out the oldest closed one")
for i = 4, 50 do JR:Decide(string.format("id%08d", i), "declined") end
JR:Decide("id00000051", "declined")
reset()
GUILD = "Ashen Vow"
siteRows(fifty)
siteRows({ { id = "id00000099", character = "Player 99" } })
check(#JR:List() == 50 and not find("id00000099"), "fifty open: the new one waits for room, nothing open is dropped")

-- fourteen days, on this side
reset()
GUILD = "Ashen Vow"
siteRows({ { id = "old1234567", character = "Marta Vilar" } })
NOW = NOW + 14 * DAY + 1
JR:Prune()
check(find("old1234567").status == "expired" and JR:OpenCount() == 0, "a request nobody answered expires in fourteen days")

-- ── The export: an optional field, in v13 ───────────────────────────────
reset()
GUILD, officer = "Ashen Vow", true
siteRows({ { id = "exp1234567", character = "Marta Vilar", class = "WARRIOR", level = 9, role = "TANK", note = "Procuro guilda" },
           { id = "exp7654321", character = "Davi Rocha", class = "MAGE", level = 14, role = "DPS" } })
JR:Decide("exp7654321", "declined")
local list = JR:ForExport()
local byId = {}
for _, r in ipairs(list or {}) do byId[r.id] = r end
check(#list == 2 and byId.exp1234567.status == "open" and byId.exp1234567.character == "Marta Vilar" and byId.exp1234567.class == "WARRIOR"
  and byId.exp1234567.level == 9 and byId.exp1234567.role == "TANK" and byId.exp1234567.note == "Procuro guilda" and byId.exp1234567.at, "the contract's shape")
check(byId.exp1234567.decidedBy == nil and byId.exp7654321.status == "declined" and byId.exp7654321.decidedBy == "Chehul Costa", "decidedBy only where somebody decided")
check(byId.exp7654321.note == nil, "a field with nothing in it is absent, never empty or null")
for _, r in ipairs(list) do
  for k, v in pairs(r) do check(type(v) == "string" or type(v) == "number", "field " .. k .. " is a plain value") end
end
NOW = NOW + 15 * DAY
JR:Prune()
local later = JR:ForExport()
check(#later == 1 and later[1].id == "exp7654321", "an expired request is not told to the site: it has its own clock")
for _, r in pairs(GuildOS.db.joinRequests) do r.status = "expired" end
check(JR:ForExport() == nil, "and with nothing to tell the field is absent")

reset()
GUILD, officer = "Ashen Vow", true
GuildOS.Client.isAnniversary = false
roster = {}   -- the export walks the roster and needs members it has no data for
siteRows({ { id = "exp1234567", character = "Marta Vilar" } })
local payload = Companion:BuildPayload()
check(payload and payload.v >= 13, "the payload that carries joinRequests is v13")
check(payload.joinRequests and #payload.joinRequests == 1 and payload.joinRequests[1].id == "exp1234567", "joinRequests rides the export")
local realExport = JR.ForExport
JR.ForExport = function() error("a bug in the requests") end
local ok, broken = pcall(Companion.BuildPayload, Companion)
check(ok and broken and broken.joinRequests == nil and broken.members ~= nil and broken.v >= 13, "joinRequests failing is left out and the rest of the export goes")
check(#errors >= 1 and errors[#errors]:find("joinRequests", 1, true), "and the error is recorded")
JR.ForExport = realExport

-- A screen that listens hears the changes, and one that errors costs the others nothing.
reset()
GUILD, officer = "Ashen Vow", true
local heardChanges = 0
JR:Listen(function() error("a screen that breaks") end)
JR:Listen(function() heardChanges = heardChanges + 1 end)
siteRows({ { id = "lis1234567", character = "Marta Vilar" } })
JR:Decide("lis1234567", "declined")
check(heardChanges == 2, "a screen hears a request come and a request decided, whatever the other screen does")

-- M4: nothing is written to a db that is not this guild's.
reset(); GUILD, officer = "Ashen Vow", true
onDb = false
siteRows({ { id = "ndb1234567", character = "Marta Vilar" } })
check(next(GuildOS.db.joinRequests or {}) == nil, "off the guild's db a request is nobody's")

-- M5: a corrupt row breaks no screen.
reset(); GUILD = "Ashen Vow"
GuildOS.db.joinRequests = { bad = "x", worse = { id = "w", status = "open" } }
check(pcall(JR.OpenCount, JR) and JR:OpenCount() == 0 and #JR:List() == 0, "a row that is not a row is dropped")

-- M9: a request from the site lights the officer's notice, once.
reset(); GUILD, officer = "Ashen Vow", true
local noticed = {}
GuildOS.JoinRequestsHeard = function(_, r) noticed[#noticed + 1] = r.id end
siteRows({ { id = UUID } })
JR:Refresh()
check(#noticed == 1 and noticed[1] == UUID, "a new site request gives the notice, once")
GuildOS.JoinRequestsHeard = nil

-- The block's numbers: text that reads as NaN or inf is no time, and never reaches a row.
for _, bad in ipairs({ "nan", "-nan", "inf", "-inf", "1e999" }) do
  reset(); GUILD, officer = "Ashen Vow", true
  GuildOSInbox = { block({
    { id = "bad1234567", character = "Davi Rocha", source = "site", status = "open", at = bad },
    { id = "ok12345678", character = "Marta Vilar", source = "site", status = "open", at = NOW - 60 },
  }) }
  local got = Import:SiteJoinRequests()
  check(#got == 1 and got[1].id == "ok12345678", bad .. ": a request with no real time is left out")
  JR:Refresh()
  check(find("bad1234567") == nil and find("ok12345678") ~= nil, bad .. ": and is no row")

  -- A block or a list dated with no real time is too old to believe, not good for ever.
  local dated = "GOSGILD1:" .. LibDeflate:EncodeForPrint(LibDeflate:CompressDeflate(Companion.EncodeJson(
    { fmt = "GOSGILD1", v = 1, guild = "Ashen Vow", at = bad, joinRequests = {} })))
  GuildOSInbox = { dated }
  Import._blockRaw, Import._blockData = nil, nil
  check(Import:GuildBlock() == nil, bad .. ": a block dated so is not read")
  local listed = "GOSRECR1:" .. LibDeflate:EncodeForPrint(LibDeflate:CompressDeflate(Companion.EncodeJson(
    { fmt = "GOSRECR1", v = 1, game = "FOREVER", at = bad, ads = {} })))
  GuildOSInbox = { listed }
  Import._recruit = nil
  check(Import:RecruitDirectory() == nil, bad .. ": nor a list")
end

-- M12: the recruiting tab hides the section where the module never starts.
local roster_ui = io.open(ADDON .. "/UI/RosterFrame.lua", "rb"):read("*a")
check(roster_ui:find("isAnniversary", roster_ui:find("Join requests", 1, true), true), "the join requests section of the recruiting tab checks for Anniversary")
check(nothingSent(), "and the last of it sent no addon message either")

print(("join-requests: %d checks passed"):format(checks))
