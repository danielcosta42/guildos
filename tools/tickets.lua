-- Ask the officers (#700, guildos-web#1646), run against the real Modules/Tickets.lua.
--
-- What this holds: a ticket is checked before it waits (a kind of the three, a subject, a message, at most
-- WAIT_MAX in KEEP); the text is tidied as the site keeps it (the game's escapes undone, a typed bar kept, control
-- characters gone, 30 lines, cut on a whole character as the site counts them); it waits in this guild's data
-- with my key and my language as Discord names it, goes up in the export with exactly the fields the site reads,
-- and is dropped after KEEP. The export carries it in the officer export and in the member's own pack, and the
-- Settings page and /gos ticket know it.
--
--   luajit -e 'ADDON="."' tools/tickets.lua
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

local NOW = 1797336000
function GetServerTime() return NOW end
local gameLocale = "ptBR"
function GetLocale() return gameLocale end

local inGuild = true
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), db = {} }
GuildOS.Compat = { PlayerName = function() return "Mira" end }
local marked = 0
GuildOS.Companion = { MarkChanged = function() marked = marked + 1 end }
function GuildOS:GetPlayerKey(n) return n .. "-Forever" end
function GuildOS:IsOnGuildDB() return inGuild end

dofile(ADDON .. "/Modules/Tickets.lua")
local T = GuildOS.Tickets
check(T ~= nil, "the module loads")

-- Pure: kinds, refusals.
check(T.IsKind("question") and T.IsKind("concern") and T.IsKind("idea"), "the three kinds")
check(not T.IsKind("bug") and not T.IsKind(nil), "no other kind")
check(T.Refusal("bug", "a", "b", 0) == "kind", "a wrong kind is refused")
check(T.Refusal("idea", "", "b", 0) == "subject", "no subject is refused")
check(T.Refusal("idea", "a", "", 0) == "body", "no message is refused")
check(T.Refusal("idea", "a", "b", T.WAIT_MAX) == "many", "too many waiting is refused")
check(T.Refusal("idea", "a", "b", T.WAIT_MAX - 1) == nil, "one under the limit passes")

-- Tidy: escapes, bars, control characters, lines, the cut.
check(T.Tidy("|cffff0000Red|r text", 100, true) == "Red text", "colours dropped")
check(T.Tidy("a || b", 100, true) == "a | b", "a typed bar kept as one")
check(T.Tidy("a||really ||cffffffff", 100, true) == "a|really |cffffffff", "a typed bar never starts an escape")
check(T.Tidy("|Hitem:19019|h[Thunderfury]|h here", 100, true) == "[Thunderfury] here", "a link keeps its text")
check(T.Tidy("a\tb\0c", 100, true) == "abc", "control characters gone")
check(T.Tidy("  \n\nline one\r\nline two  \n\n", 100, false) == "line one\nline two", "blank ends gone, lines kept")
check(T.Tidy("one\ntwo", 100, true) == "one two", "a subject is one line")
local many = {}
for i = 1, 40 do many[i] = "l" .. i end
local kept = T.Tidy(table.concat(many, "\n"), 1500, false)
local n = 0
for _ in kept:gmatch("[^\n]+") do n = n + 1 end
check(n == 30, "at most 30 lines (" .. n .. ")")
check(T.Tidy(string.rep("a", 120), 100, true) == string.rep("a", 100), "cut at max characters")
local accents = string.rep("é", 120)  -- 2 bytes each
check(T.Tidy(accents, 100, true) == string.rep("é", 100), "the cut counts characters, not bytes")
check(T.Cut("aé日", 2) == "aé" and T.Cut("aé日", 3) == "aé日", "never inside a character")
check(T.Tidy(nil, 10, true) == "", "nothing is empty")

-- Ids and language.
local id = T.NewId(NOW)
check(id:find("^g:[%w_%-]+$") and #id <= 40, "an id the site takes: " .. id)
check(T.LocaleTag("ptBR") == "pt-BR" and T.LocaleTag("zhTW") == "zh-TW" and T.LocaleTag("deDE") == "de", "the game's language as Discord names it")
check(T.LocaleTag("itIT") == "en-US", "a language the site lacks reads as English")

-- Send: it waits with my key and language.
check(T:ForExport() == nil, "nothing to export at first")
local item, why = T:Send("concern", " Loot  rules ", "Why was\n\nthe |cff00ff00sword|r given away?")
check(item and not why, "a ticket is written")
check(item.key == "Mira-Forever" and item.kind == "concern" and item.subject == "Loot rules", "key, kind, subject")
check(item.body == "Why was\n\nthe sword given away?" and item.locale == "pt-BR" and item.at == NOW, "body, language, time")
check(GuildOS.db.tickets[item.id] == item, "kept in this guild's data")
check(marked == 1, "the warmed-up export is built again")
local _, w2 = T:Send("idea", "", "x")
check(w2 == "subject", "an empty subject is refused on send")
local _, w3 = T:Send("nope", "a", "b")
check(w3 == "kind", "a wrong kind is refused on send")

-- The export: exactly the fields the site reads, the oldest first.
NOW = NOW + 60
gameLocale = "deDE"
local second = T:Send("question", "Raid time", "When do we start?")
local out = T:ForExport()
check(#out == 2 and out[1].id == item.id and out[2].id == second.id, "the oldest first")
local fields = {}
for k in pairs(out[1]) do fields[#fields + 1] = k end
table.sort(fields)
check(table.concat(fields, ",") == "at,body,id,key,kind,locale,subject", "only the site's fields: " .. table.concat(fields, ","))
check(out[2].locale == "de", "each ticket keeps the language it was written in")

-- The limit over KEEP.
for i = 3, T.WAIT_MAX do check(T:Send("idea", "n" .. i, "b"), "ticket " .. i) end
local _, full = T:Send("idea", "one more", "b")
check(full == "many", "the limit holds")

-- Dropped after KEEP.
NOW = NOW + T.KEEP + 61
check(T:Prune() == T.WAIT_MAX, "everything older than KEEP goes")
check(T:ForExport() == nil and #T:Waiting() == 0, "nothing waits after")
check(T:Send("idea", "again", "b"), "room again after KEEP")

-- Not in a guild.
inGuild = false
local _, ng = T:Send("idea", "a", "b")
check(ng == "guild", "no guild, no ticket")
inGuild = true

-- The wiring: the toc, the module list, both exports, the page, the command.
local function read(p)
  local f = assert(io.open(ADDON .. "/" .. p, "rb"))
  local s = f:read("*a")
  f:close()
  return s
end
check(read("GuildOS.toc"):find("Modules\\Tickets.lua", 1, true), "in the toc")
check(read("Core/Core.lua"):find('{ "Tickets" }', 1, true), "started with the modules")
local exp = read("Modules/CompanionExport.lua")
local a = exp:find("payload.tickets = GuildOS.Tickets", 1, true)
check(a and exp:find("payload.tickets = GuildOS.Tickets", a + 1, true), "in the officer export and the member's own pack")
check(read("UI/SettingsPanel.lua"):find('L["Ask the officers"]', 1, true), "the Profile page has the section")
check(read("Core/Commands.lua"):find('msg == "ticket"', 1, true), "/gos ticket")

print(string.format("tickets: %d checks passed", checks))
