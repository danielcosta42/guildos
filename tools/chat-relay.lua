-- Every client carries the guild's /g (Modules/ChatRelay.lua, audit C1, issue #618):
--   * a /g line from a guildmate is offered to each ready channel and carried after a wait, unless its speaker or
--     another client carried it meanwhile;
--   * the relay names the speaker, never the relaying client, and is drawn once: the speaker's own line and a relay
--     of it are one line;
--   * nothing is relayed where the channel takes no addon message, in a chat lockdown, or past the per-minute cap.
--   luajit -e 'ADDON="."' tools/chat-relay.lua
ADDON = ADDON or "."

local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then
    io.stderr:write("FAIL: " .. what .. "\n")
    os.exit(1)
  end
end

local clock = 1000
function GetTime() return clock end
local timers = {}
local addonOK, lockdown = true, false
local sent = {}
GuildOS = {
  Compat = {
    IsSecret = function() return false end,
    ChannelAddonOK = function() return addonOK end,
    InChatLockdown = function() return lockdown end,
    After = function(s, fn) timers[#timers + 1] = { at = clock + s, fn = fn } end,
    SendAddonMessage = function(prefix, msg, kind, index) sent[#sent + 1] = { prefix = prefix, msg = msg, kind = kind, index = index } end,
  },
}
function GuildOS:SafeCall(fn, ...) return true, fn(...) end
local function run(to)
  clock = to
  local due = {}
  for i = #timers, 1, -1 do
    if timers[i].at <= clock then due[#due + 1] = table.remove(timers, i) end
  end
  for i = #due, 1, -1 do due[i].fn() end
end

local learnt = {}
-- The link's pure parts the relay reads, as AllianceLink has them (protocol 2: "g<code> <guild># <text>").
GuildOS.AllianceLink = {
  ClassOfGuid = function(guid) return guid == "G-Mage" and "MAGE" or nil end,
  LearnClass = function(who, class, said) learnt[#learnt + 1] = { who = who, class = class, said = said } end,
  IsMe = function(name) return tostring(name):match("^Me") ~= nil end,
  Speaker = function(name) return (tostring(name):gsub("%-.*$", "")) end,
  Code = function(guild) return guild:sub(1, 2):upper() end,
  Split = function(_, code, text, guild) return { "g" .. code .. " " .. guild .. "# " .. text } end,
  Decode = function(line)
    local code, guild, text = line:match("^g(%S+) (.-)# (.*)$")
    return code, guild, text
  end,
}
dofile(ADDON .. "/Modules/ChatRelay.lua")
local R = GuildOS.ChatRelay
math.random = function() return 0.5 end

local delivered = {}
local ready = true
R:Register({ id = "ally", ready = function() return ready end, index = function() return 7 end,
             mine = function() return "Guilda A" end, isChannel = function(b) return b == "GOSANUCLEO" end,
             deliver = function(author, line) delivered[#delivered + 1] = { author = author, line = line } end })

-- Encode and decode.
local msg = R.Encode("Ana-Realm", "gGU Guilda A# hello")
check(msg == "1\tAna-Realm\tgGU Guilda A# hello", "a relay is the protocol, the speaker and the channel line")
local a, l = R.Decode(msg)
check(a == "Ana-Realm" and l == "gGU Guilda A# hello", "and reads back")
check(R.Decode("2\tAna\tx") == nil and R.Decode("junk") == nil, "another protocol or junk is nothing")
check(R.Encode("Ana", string.rep("x", 260)) == nil, "a relay past 255 bytes is not sent")

-- A guildmate's line nobody carried: relayed once, after the wait.
R:OnGuildLine("hello all", "Ana-Realm")
check(#timers == 1 and #sent == 0, "a guildmate's /g waits before it is carried")
run(clock + R.RELAY_WAIT + R.RELAY_SPREAD)
check(#sent == 1 and sent[1].prefix == R.PREFIX and sent[1].kind == "CHANNEL" and sent[1].index == 7,
  "nobody carried it: this client relays it on the channel")
check(sent[1].msg == "1\tAna-Realm\tgGU Guilda A# hello all", "naming the speaker, with our guild's line")

-- The speaker's client said it meanwhile: nothing to carry.
sent = {}
R:OnGuildLine("second line", "Bia-Realm")
check(R:Arrived("ally", "Bia", "second line", "author") == true, "the speaker's own line is drawn")
run(clock + 10)
check(#sent == 0 and R.stats.skipped == 1, "the speaker carried it: not relayed")

-- Another client's relay came first: not relayed, and that relay was drawn once.
R:OnAddon(R.Encode("Caio-Realm", "gGU Guilda A# third"), "Dani-Realm", 7, "GOSANUCLEO")
check(#delivered == 1 and delivered[1].author == "Caio-Realm", "a relay heard is drawn as its speaker's line")
R:OnGuildLine("third", "Caio-Realm")
run(clock + 10)
check(#sent == 0, "a line already relayed by another client is not relayed again")
R:OnAddon(R.Encode("Caio-Realm", "gGU Guilda A# third"), "Edu-Realm", 7, "GOSANUCLEO")
check(#delivered == 1 and R.stats.twice >= 1, "a second relay of the same line is not drawn")
check(R:Arrived("ally", "Caio", "third", "author") == false, "nor the speaker's own when a relay was drawn first")
check(R:Arrived("ally", "Caio", "third", "author") == true, "but the speaker saying it again is a new line")

-- A relay never names the relaying client as the speaker, and our own lines are not drawn.
R:OnAddon(R.Encode("Fabi-Realm", "gGU Guilda A# mine"), "Fabi-Realm", 7, "GOSANUCLEO")
check(#delivered == 1, "a client relaying itself is ignored")
R:OnAddon(R.Encode("Me-Realm", "gGU Guilda A# ours"), "Gabi-Realm", 7, "GOSANUCLEO")
check(#delivered == 1, "our own line, carried by a guildmate, is not drawn again")
R:OnAddon(R.Encode("Hugo-Realm", "gGU Guilda A# other"), "Ivo-Realm", 3, "GOSOTHER")
check(#delivered == 1, "a relay on another channel is not ours")

-- Our own /g is never offered; nor anything where the channel takes no addon message.
R:OnGuildLine("from me", "Me-Realm")
check(#timers == 0, "our own /g is not offered")
addonOK = false
R:OnGuildLine("no addon", "Joao-Realm")
check(#timers == 0, "no addon messages on the channel: nothing offered")
addonOK = true
-- A lockdown when its turn comes: held.
lockdown = true
R:OnGuildLine("lockdown", "Kai-Realm")
run(clock + 10)
check(#sent == 0 and R.stats.refused >= 1, "a chat lockdown holds the relay")
lockdown = false
-- Not ready (not in the channel, or the chat not sent there): not offered.
ready = false
R:OnGuildLine("not ready", "Leo-Realm")
check(#timers == 0, "a channel not ready is not offered the line")
ready = true

-- The per-minute cap (a fresh minute).
sent = {}
clock = clock + 120
for i = 1, R.PER_MINUTE + 3 do R:OnGuildLine("burst " .. i, "Mia" .. i .. "-Realm") end
run(clock + 10)
check(#sent == R.PER_MINUTE, "at most PER_MINUTE relays a minute from one client")

-- The speaker's class goes before their carried line (#726), once per CLASS_EVERY; older clients read nothing in it.
sent, timers = {}, {}
clock = clock + 120
R:OnGuildLine("with class", "Nina-Realm", "G-Mage")
run(clock + 10)
check(#sent == 2 and sent[1].msg == "2\tNina-Realm\tMAGE" and R.Decode(sent[2].msg) == "Nina-Realm", "the class, then the line")
check(R.Decode(sent[1].msg) == nil, "a client from before it draws nothing for the class")
R:OnGuildLine("again", "Nina-Realm", "G-Mage")
run(clock + 10)
check(#sent == 3, "the class is not said again at once")
clock = clock + R.CLASS_EVERY + 1
R:OnGuildLine("later", "Nina-Realm", "G-Mage")
run(clock + 10)
check(#sent == 5, "and is after CLASS_EVERY")
-- #770: somebody who joins heard no class; and the carrier's roster names one its game does not know by GUID.
R:Joined("ally")
R:OnGuildLine("for the newcomer", "Nina-Realm", "G-Mage")
run(clock + 10)
check(#sent == 7 and sent[6].msg == "2\tNina-Realm\tMAGE", "the class is said again after somebody joins")
GuildOS.GuildManager = { GetRosterIndex = function(_, who) return who == "Otto" and 3 or nil end }
GuildOS.RosterInfo = function(i) if i == 3 then return "Otto-Realm", "R", 4, 60, "Hunter", "", "", "", true, 0, "HUNTER" end end
R:OnGuildLine("by the roster", "Otto-Realm", "G-Unknown")
run(clock + 10)
check(#sent == 9 and sent[8].msg == "2\tOtto-Realm\tHUNTER", "no GUID known: the class of the roster")
GuildOS.GuildManager, GuildOS.RosterInfo = nil, nil
local drawn = #delivered
R:OnAddon("2\tOto-Realm\tMAGE", "Gabi-Realm", 7, "GOSANUCLEO")
check(#delivered == drawn and #learnt == 1 and learnt[1].who == "Oto" and learnt[1].class == "MAGE" and learnt[1].said,
  "a class heard is learnt, nothing drawn")
sent = {}
R:OnGuildLine("told by another", "Oto-Realm", "G-Mage")
run(clock + 10)
check(#sent == 1, "a class another client said is not said again")
R:OnAddon("2\tPia-Realm\tMAGE", "Gabi-Realm", 3, "GOSOTHER")
check(#learnt == 1, "nor learnt from another channel")
sent = {}
R:OnGuildLine("no guid", "Rui-Realm")
run(clock + 10)
check(#sent == 1, "no class known: the line alone")

-- One line, read differently by each client (#729): a quest link's colour, the mature language filter's symbols.
do
  local function quest(color, level) return "need |cff" .. color .. "|Hquest:8310:" .. level .. "|h[The Hunt]|h|r pls" end
  check(R.LineText(quest("ffff00", 60)) == "need <quest:8310> pls", "a link reads by its kind and id")
  check(R.LineText("|cnIQ4:|Hitem:19019::::|h[X]|h|r") == "<item:19019>", "with a named colour too")
  local function same(a, b) return R.SameLine(R.LineText(a), R.LineText(b)) end
  check(same("thats darn", "thats %^&*") and same("thats %^&*", "thats !@#$"), "the filter's symbols are the word they cover")
  check(same("m\195\169rda sim", "!@#$% sim"), "a letter of two bytes is one symbol")
  check(not same("thats darn", "thats good") and not same("this darn", "thats %^&*"), "other words are other lines")
  check(not same("wow!!!", "wow???") and not same("wow!", "wow?"), "a player's own punctuation is not the filter's")
  check(not same("darn", "darn it") and not same("%^&*", "darn it"), "nor a line of another length")
  check(R.IsFiltered("thats %^&*") and not R.IsFiltered("50% off!!! #1"), "a filtered line is told apart")

  clock = clock + 120
  timers, sent = {}, {}
  local n = #delivered
  for i, color in ipairs({ "808080", "ffff00", "ff2020" }) do
    R:OnAddon(R.Encode("Sol-Realm", "gGU Guilda A# " .. quest(color, 50 + i)), "Edu" .. i .. "-Realm", 7, "GOSANUCLEO")
  end
  check(#delivered == n + 1, "three relays of one quest link: drawn once")
  R:OnGuildLine(quest("40c040", 41), "Sol-Realm")
  run(clock + 15)
  check(#sent == 0, "and not carried a fourth time")

  clock = clock + 120
  check(R:Arrived("ally", "Tom", "thats darn", "author"), "the speaker's own words are drawn")
  R:OnAddon(R.Encode("Tom-Realm", "gGU Guilda A# thats %^&*"), "Edu-Realm", 7, "GOSANUCLEO")
  R:OnAddon(R.Encode("Tom-Realm", "gGU Guilda A# thats !@#$"), "Dani-Realm", 7, "GOSANUCLEO")
  check(#delivered == n + 1, "the filtered copies of it are not")
  R:OnAddon(R.Encode("Tom-Realm", "gGU Guilda A# thats good"), "Dani-Realm", 7, "GOSANUCLEO")
  check(#delivered == n + 2, "another line of theirs is")

  clock = clock + 120
  timers, sent = {}, {}
  R:OnGuildLine("thats %^&*", "Uli-Realm")
  R:OnGuildLine("all good", "Uli-Realm")
  run(clock + R.RELAY_WAIT + R.RELAY_SPREAD)
  check(#sent == 1 and sent[1].msg:find("all good", 1, true), "a filtered copy waits after everybody else's")
  run(clock + R.RELAY_WAIT + R.RELAY_SPREAD)
  check(#sent == 2, "and is carried when nobody had the words")
end

check(R:StatusLine():find("relay: offered", 1, true) ~= nil, "/gos ally status has a relay line")
print(("chat-relay: %d checks passed"):format(checks))
