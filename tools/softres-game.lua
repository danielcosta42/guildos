-- In-game soft reserves (issue #544, specs/softres-game), run through the real SoftResSystem and SoftResGame under a
-- stubbed client: a host's window (open, picks by addon and by "!sr" whisper, limits, close), a raider's copy of the
-- book from the host's messages, messages from anybody else ignored, the merge with an imported sheet, the "Post to
-- raid" lines, and both loot lists loading on their own game.
--
--   luajit -e 'ADDON="."' tools/softres-game.lua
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

strlower = string.lower
local clock = 1795000000
function GetServerTime() return clock end
function GetTime() return clock end
function CreateFrame() return { RegisterEvent = function() end, SetScript = function() end } end

-- The raid: index -> { name, rank (2 leader, 1 assist), class file }
local raid = {}
local inRaid = true
local amLeader = false
function IsInRaid() return inRaid end
function UnitIsGroupLeader() return amLeader end
function GetRaidRosterInfo(i)
  local r = raid[i]
  if not r then return nil end
  return r[1], r[2], 1, 60, r[3], r[3]
end

local chat, sent, printed, whispers = {}, {}, {}, {}
timers = {}
local function runTimers() local t = timers; timers = {}; for _, fn in ipairs(t) do fn() end end
function SendChatMessage(msg, kind, _, to)
  if kind == "WHISPER" then whispers[#whispers + 1] = { to = to, msg = msg } else chat[#chat + 1] = msg end
end

local myName = "Host"
local mlIndex = nil
local hardwareWhisper = false
GuildOS = {
  Client = { isRetail = false, isAnniversary = false },
  L = setmetatable({}, { __index = function(_, k) return k end }),
  Colors = {},
  db = {},
}
GuildOS.Compat = {
  SendAddonMessage = function(prefix, msg, channel) sent[#sent + 1] = { prefix = prefix, msg = msg, channel = channel } end,
  RegisterEvent = function() end,
  RegisterAddonPrefix = function() end,
  GetItemInfo = function() return nil end,
  IsSecret = function() return false end,
  PlayerName = function() return myName end,
  UnitWholeName = function(unit)
    local i = tonumber(unit:match("raid(%d+)"))
    return raid[i] and raid[i][1]
  end,
  After = function(_, fn) timers[#timers + 1] = fn end,
  NeedsHardware = function(kind) return kind == "whisper" and hardwareWhisper end,
}
function GuildOS:Print(msg) printed[#printed + 1] = msg end
function GuildOS:SafeCall(fn, ...) return fn(...) end
function GuildOS:ShortName(n) return n and n:match("^([^%-]+)") or n end
function GuildOS:IsMySender(s) return self:ShortName(s) == myName end
GuildOS.LootRule = { InWindow = function(start, t) return t - start < 8 * 3600 end }

local function indexOf(sender)
  local n = GuildOS:ShortName(sender)
  for i, r in pairs(raid) do if r[1] == n then return i end end
  return nil
end
GuildOS.LootMaster = {
  SenderRaidIndex = function(_, s) return indexOf(s) end,
  IsMasterLooter = function() return mlIndex ~= nil and raid[mlIndex] and raid[mlIndex][1] == myName end,
  IsFromMasterLooter = function(_, s) return mlIndex ~= nil and indexOf(s) == mlIndex end,
  SafeSendChat = function(_, msg) chat[#chat + 1] = msg end,
  SafeSendChatAuto = function(_, msg) printed[#printed + 1] = msg end,
  FitNames = function(_, names) return table.concat(names, ", ") end,
}

-- The loot lists: each loads only on its own game.
GuildOS.Client.isAnniversary = true
dofile(ADDON .. "/Data/SoftResLootForever.lua")
check(GuildOS.SoftResLoot == nil, "Forever's list does not load on Anniversary")
dofile(ADDON .. "/Data/SoftResLootAnniversary.lua")
check(GuildOS.SoftResLoot and GuildOS.SoftResLoot.game == "anniversary", "Anniversary's list loads on Anniversary")
local kara
for _, r in ipairs(GuildOS.SoftResLoot.raids) do if r.key == "kara" then kara = r end end
check(kara and #kara.bosses > 5, "Karazhan is listed with its bosses")
GuildOS.SoftResLoot = nil
GuildOS.Client.isAnniversary = false
dofile(ADDON .. "/Data/SoftResLootAnniversary.lua")
check(GuildOS.SoftResLoot == nil, "Anniversary's list does not load on Forever")
dofile(ADDON .. "/Data/SoftResLootForever.lua")
local data = GuildOS.SoftResLoot
check(data and data.game == "forever", "Forever's list loads on Forever")
local keys = {}
for _, r in ipairs(data.raids) do
  keys[r.key] = r
  for _, b in ipairs(r.bosses) do
    for _, id in ipairs(b.items) do
      check(data.items[id] and type(data.items[id][1]) == "string" and data.items[id][1] ~= "", "item " .. id .. " has a name")
    end
  end
end
check(keys["forever-onyxia"] and keys["barrow-deeps"] and keys["forever-hyjal"], "Forever's three raids are listed")

dofile(ADDON .. "/Modules/SoftResSystem.lua")
dofile(ADDON .. "/Modules/SoftResGame.lua")
local SR, G = GuildOS.SoftRes, GuildOS.SoftResGame

-- Two ids of Onyxia's list, one of Barrow Deeps'.
local ony = keys["forever-onyxia"].bosses[1].items
local A, B, Cc, D = ony[1], ony[2], ony[3], ony[4]
local OTHER = keys["barrow-deeps"].bosses[1].items[1]
-- An item whose name is the only one of its kind in Onyxia's list (her head comes twice: Horde's and Alliance's).
local UNIQ
for _, id in ipairs(ony) do
  local n, seen = data.items[id][1], 0
  for _, o in ipairs(ony) do if data.items[o][1] == n then seen = seen + 1 end end
  if seen == 1 and id ~= A and id ~= B and id ~= Cc then UNIQ = id; break end
end
local nameU = data.items[UNIQ][1]

local function reset()
  GuildOS.db = {}
  chat, sent, printed, whispers = {}, {}, {}, {}
end
local function lastSent(cmd)
  for i = #sent, 1, -1 do if sent[i].msg:sub(1, #cmd + 1) == cmd .. "|" then return sent[i].msg end end
  return nil
end

----------------------------------------------------------------------
-- Host
----------------------------------------------------------------------
reset()
raid = { { "Host", 2, "WARRIOR" }, { "Ana", 0, "MAGE" }, { "Bo", 0, "PRIEST" } }
amLeader = false
check(G:Open("forever-onyxia", 2, 20) == nil, "a raider who is neither leader nor master looter cannot open")
amLeader = true
check(G:Open("nowhere", 2, 20) == nil, "an unknown raid is refused")
check(G:Open("forever-onyxia", 2, 20) == true, "the leader opens a window")
local b = G:Book()
check(b and b.raid == "forever-onyxia" and b.max == 2 and b.open, "the book is open for Onyxia, 2 each")
check(b.endsAt == clock + 20 * 60, "it ends in 20 minutes")
check(lastSent("OPEN") == string.format("OPEN|%s|forever-onyxia|2|%d|1", b.id, b.endsAt), "OPEN goes to the raid")
check(#chat == 1 and chat[1]:find("Onyxia's Lair", 1, true) and chat[1]:find("!sr", 1, true), "the raid's chat hears it, with !sr")
check(G:IsOpen() and G:AmHost(), "open, and this client is its host")

-- A raider's PICK by addon
G:OnAddon("GuildOSSR", "PICK|" .. b.id .. "|" .. A .. "," .. B, "RAID", "Ana-Realm")
check(#G:PicksOf("Ana") == 2, "Ana's two picks are taken")
check(lastSent("HAS") == string.format("HAS|%s|Ana|mage|%d,%d", b.id, A, B), "HAS tells the raid Ana's list")
G:OnAddon("GuildOSSR", "PICK|" .. b.id .. "|" .. A .. "," .. B .. "," .. Cc, "RAID", "Ana")
check(#G:PicksOf("Ana") == 2 and lastSent("NO"):find("|limit$"), "a third pick is over the limit: dropped, NO limit")
G:OnAddon("GuildOSSR", "PICK|" .. b.id .. "|" .. OTHER, "RAID", "Bo")
check(#G:PicksOf("Bo") == 0 and lastSent("NO"):find("|list$"), "an item of another raid is refused")
G:OnAddon("GuildOSSR", "PICK|" .. b.id .. "|" .. A, "RAID", "Stranger")
check(G:Book().picks["stranger"] == nil, "somebody outside the raid is not taken")
G:OnAddon("GuildOSSR", "PICK|FFFFFF|" .. A, "RAID", "Bo")
check(#G:PicksOf("Bo") == 0, "a PICK for another book is ignored")

-- The merge with the sheet in force
check(#SR:GetReserves(A) == 1 and SR:GetReserves(A)[1].name == "Ana", "SoftRes reads the game's reserves")
SR:LoadItems({ [A] = { { name = "Bo", class = "priest", note = "", plusOnes = 0 } },
               [D] = { { name = "Ana", class = "mage", note = "", plusOnes = 0 } } }, "csv", nil)
local holders = {}
for _, e in ipairs(SR:GetReserves(A)) do holders[#holders + 1] = e.name end
table.sort(holders)
check(table.concat(holders, ",") == "Ana,Bo", "the imported sheet and the game's are read together")
check(#SR:GetReserves(D) == 1, "the imported sheet's own reserve stays")
check(G:BaseCount("Ana") == 1 and G:RoomFor("Ana") == 1, "Ana's imported reserve counts toward her limit")
G:OnAddon("GuildOSSR", "PICK|" .. b.id .. "|" .. A .. "," .. B, "RAID", "Ana")
check(#G:PicksOf("Ana") == 1, "with one imported reserve, Ana keeps one in the game")

-- "!sr" whispers
whispers, printed = {}, {}
check(G:OnWhisper("hello", "Bo") == false, "another whisper is not ours")
check(G:OnWhisper("!sr " .. "|cffa335ee|Hitem:" .. Cc .. "::::::::60:::::|h[x]|h|r", "Bo") == true, "!sr with a link is ours")
check(#G:PicksOf("Bo") == 1 and G:PicksOf("Bo")[1] == Cc, "!sr by link reserves the item")
check(#whispers == 1 and whispers[1].to == "Bo" and whispers[1].msg:find("(1/1)", 1, true), "Bo is whispered his list (1/1: one imported)")
G:OnWhisper("!SR", "Bo")
check(whispers[#whispers].msg:find("1/1", 1, true), "!sr alone lists his reserves")
G:OnWhisper("!sr clear", "Bo")
check(#G:PicksOf("Bo") == 0, "!sr clear removes them")
G:OnWhisper("!sr " .. nameU:upper(), "Bo")
check(#G:PicksOf("Bo") == 1 and G:PicksOf("Bo")[1] == UNIQ, "!sr by exact name (any case) reserves it")
G:OnWhisper("!sr clear", "Bo")
G:OnWhisper("!sr " .. data.items[A][1], "Bo")
check(#G:PicksOf("Bo") == 0 and whispers[#whispers].msg:find("items match", 1, true), "a name two items share asks for more")
G:OnWhisper("!sr " .. nameU, "Bo")
G:OnWhisper("!sr zzzzzz", "Bo")
check(whispers[#whispers].msg:find("No item of", 1, true), "a name nothing matches says so")
hardwareWhisper = true
local before = #whispers
G:OnWhisper("!sr", "Bo")
check(#whispers == before and printed[#printed]:find("[>Bo]", 1, true), "where an event may not whisper, the host reads the answer")
hardwareWhisper = false

-- Post to raid
chat = {}
check(G:PostToRaid() == true, "posting succeeds")
for _, line in ipairs(chat) do check(#line <= 255 and line:sub(1, 5) == "[SR] ", "a posted line fits the chat: " .. line) end
check(#chat >= 2, "an item a line")

-- Close, and picks after it
chat = {}
check(G:Close() == true and not G:IsOpen(), "the host closes the window")
check(lastSent("CLOSE") == "CLOSE|" .. b.id, "CLOSE goes to the raid")
check(chat[1] and chat[1]:find("closed", 1, true), "the raid's chat hears it")
G:OnAddon("GuildOSSR", "PICK|" .. b.id .. "|" .. B, "RAID", "Bo")
check(G:PicksOf("Bo")[1] == UNIQ, "a PICK after closing changes nothing")
check(#SR:GetReserves(UNIQ) >= 1, "the reserves stay for the night after closing")
-- Reopening the same raid keeps the book
local id = b.id
G:Open("forever-onyxia", 3, 0)
check(G:Book().id == id and G:Book().max == 3 and G:Book().endsAt == 0 and #G:PicksOf("Ana") == 1, "reopening keeps the picks")
-- The points read the night's game reserves after it too (SR+, Points.lua)
check(G:ItemsOpenedIn(clock - 3600, clock + 3600) ~= nil, "the night's reserves are read for its points")
check(G:ItemsOpenedIn(clock + 3600, clock + 7200) == nil, "another night's are not")
-- The next night it no longer counts
clock = clock + 9 * 3600
check(not G:InForce() and G:Items() == nil, "the book ends with its night")
clock = clock - 9 * 3600

-- Ending by time
G:Open("forever-onyxia", 2, 10)
clock = clock + 11 * 60
check(not G:IsOpen(), "past its end the window is closed")
clock = clock - 11 * 60

----------------------------------------------------------------------
-- A raider's client
----------------------------------------------------------------------
reset()
myName = "Ana"
amLeader = false
raid = { { "Lead", 2, "WARRIOR" }, { "Ana", 0, "MAGE" }, { "Bo", 0, "PRIEST" } }
G:OnAddon("GuildOSSR", "OPEN|ABC123|forever-onyxia|2|0|1", "RAID", "Bo")
check(G:Book() == nil, "an OPEN from somebody who is no host is ignored")
local opened = 0
G.OnOpened = function() opened = opened + 1 end
G:OnAddon("GuildOSSR", "OPEN|ABC123|forever-onyxia|2|0|1", "RAID", "Lead")
check(G:Book() and G:Book().id == "ABC123" and G:IsOpen() and opened == 1, "the leader's OPEN opens this client's book")
G:OnAddon("GuildOSSR", "OPEN|ABC123|forever-onyxia|2|0|1", "RAID", "Lead")
check(opened == 1, "the same OPEN again does not pop the picker twice")
G:OnAddon("GuildOSSR", "HAS|ABC123|Bo|priest|" .. A, "RAID", "Lead")
check(#SR:GetReserves(A) == 1 and SR:GetReserves(A)[1].name == "Bo", "HAS fills the book")
G:OnAddon("GuildOSSR", "HAS|ABC123|Bo|priest|" .. B, "RAID", "Bo")
check(SR:GetReserves(B)[1] == nil, "a HAS from somebody who is no host is ignored")
sent = {}
check(G:Toggle(A) == true and lastSent("PICK") == "PICK|ABC123|" .. A, "a raider's toggle asks the host")
check(#G:PicksOf("Ana") == 1, "the raider's own list shows the pick while the host answers")
check(G:Book().picks["ana"] == nil, "the book itself waits for the host")
G:Toggle(B)
check(lastSent("PICK") == "PICK|ABC123|" .. A .. "," .. B, "a second click before the answer builds on the first")
G:OnAddon("GuildOSSR", "HAS|ABC123|Ana|mage|" .. A .. "," .. B, "RAID", "Lead")
check(G.pending == nil and #G:PicksOf("Ana") == 2, "the host's HAS replaces the pending list")
G:OnAddon("GuildOSSR", "HAS|ABC123|Ana|mage|" .. A, "RAID", "Lead")
sent = {}
G:Toggle(B)
check(lastSent("PICK") == "PICK|ABC123|" .. A .. "," .. B, "a second toggle sends the whole list")
printed = {}
runTimers()
check(G.pending == nil and printed[1] and printed[1]:find("did not answer", 1, true), "a PICK nobody answers is said, and dropped")
G:OnAddon("GuildOSSR", "HAS|ABC123|Ana|mage|" .. A .. "," .. B, "RAID", "Lead")
check(G:Toggle(Cc) == nil, "a third is refused at the limit, before asking")
G:Toggle(A)
check(lastSent("PICK") == "PICK|ABC123|" .. B, "toggling a held item removes it")
printed = {}
G:OnAddon("GuildOSSR", "NO|ABC123|Ana|limit", "RAID", "Lead")
check(printed[1] == "You are at your soft reserve limit.", "a NO for this raider is said")
G:OnAddon("GuildOSSR", "NO|ABC123|Bo|limit", "RAID", "Lead")
check(#printed == 1, "a NO for somebody else is not")
sent = {}
G:OnAddon("GuildOSSR", "HAS|DEF456|Bo|priest|" .. A, "RAID", "Lead")
G:OnAddon("GuildOSSR", "HAS|DEF456|Ana|mage|" .. A, "RAID", "Lead")
local asks = 0
for _, s in ipairs(sent) do if s.msg == "ASK|DEF456" then asks = asks + 1 end end
check(asks == 1, "a HAS of a book never heard asks for it, once")
-- A second host's window does not replace the open one
G:OnAddon("GuildOSSR", "OPEN|FEDCBA|forever-onyxia|2|0|1", "RAID", "Lead2")
check(G:Book().id == "ABC123", "an OPEN by someone who is not a host is ignored")
raid[4] = { "Lead2", 0, "ROGUE" }; mlIndex = 4
G:OnAddon("GuildOSSR", "OPEN|FEDCBA|forever-onyxia|2|0|1", "RAID", "Lead2")
check(G:Book().id == "ABC123", "the master looter's second window does not replace the leader's open one")
mlIndex = nil; raid[4] = nil
-- A raider cannot close the host's window nor post it
check(G:Close() == false and G:IsOpen(), "a raider's /gos sr close closes nothing")
check(G:PostToRaid() == nil, "a raider cannot post the reserves")
G:OnAddon("GuildOSSR", "CLOSE|ABC123", "RAID", "Lead")
check(not G:IsOpen() and G:Toggle(A) == nil, "after CLOSE nothing more is picked")
G:OnAddon("GuildOSSR", "PICK|ABC123|" .. A, "RAID", "Bo")
check(G:Book().picks["bo"].items[1] == A, "a raider's client never takes a PICK")
-- Forever's surnames: a sheet naming "Ana" is the raid's "Ana Lima"
check(G.SameRaider("Ana", "Ana Lima") and G.SameRaider("ana lima", "Ana") and not G.SameRaider("Ana", "Anabel Lima")
  and not G.SameRaider("Ana Lima", "Ana Costa"), "a first name alone is the raider whose whole name starts with it")
-- A late joiner with no book asks for whatever is open
reset()
myName = "Host"; amLeader = true
raid = { { "Host", 2, "WARRIOR" }, { "Ana", 0, "MAGE" } }
G.wasInRaid = false
G:Open("forever-onyxia", 2, 0)
sent = {}
G:OnAddon("GuildOSSR", "ASK|", "RAID", "Ana")
check(lastSent("OPEN") ~= nil, "an ASK with no id gets the open book")
sent = {}
G:OnAddon("GuildOSSR", "ASK|", "RAID", "Ana")
check(lastSent("OPEN") == nil and #timers > 0, "a second ASK inside the gap waits for its end")
runTimers()
check(lastSent("OPEN") ~= nil, "and is answered then")
-- Post to raid never reads out a hidden sheet
GuildOS.SiteLoot = { Reserves = function() return { items = { [A] = { { name = "Ana" } } }, hidden = true } end }
chat = {}
check(G:PostToRaid() == nil and #chat == 0, "a sheet the site hides is never posted")
GuildOS.SiteLoot = nil
-- The host passes the lead: the window closes
amLeader = false
sent = {}
G.wasInRaid = true
G:OnRoster()
check(not G:Book().open and lastSent("CLOSE") ~= nil, "a host who lost the lead closes the window")
-- A raider joining sends ASK with no book
myName = "Ana"; GuildOS.db = {}
sent = {}
G.wasInRaid = false
G:OnRoster()
check(lastSent("ASK") == "ASK|", "a raider joining with no book asks for any")

-- The site hides the sheet: no window over it
amLeader = true
GuildOS.SiteLoot = { Reserves = function() return { items = {}, hidden = true } end }
check(G:Open("forever-onyxia", 2, 20) == nil, "no window over a sheet the site hides")
GuildOS.SiteLoot = nil

print(string.format("softres-game: %d checks passed", checks))
