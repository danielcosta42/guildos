----------------------------------------------------------------------
-- Guild OS - Ask the officers: a ticket from the game (issue #700, guildos-web#1646, the site's specs/176)
--
-- A member writes a question, a concern or an idea for the officers (Settings › Profile). It waits here, in
-- this guild's saved data, and goes up in the companion's next export (GOSCOMP1 `tickets`, the member's own
-- pack and the officer export alike). The site posts it in the channel the guild chose for tickets, under the
-- Discord person the character is linked to, and the officers' answer comes back by a Discord DM from the
-- GuildOS bot: nothing comes back down to the game.
--
-- Nothing goes over the guild's addon channel: a ticket is between the member and the officers.
-- The site counts each id once (`TicketSeen`), so an item uploaded again is never posted twice; it stays here
-- KEEP seconds (the companion may upload later) and is dropped after. The addon never knows what went up, so a
-- ticket cannot be taken back from here: once on Discord, the officers close it there.
--
-- The store: db.tickets[id] = { id, key, kind, subject, body, at, locale }.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local Tickets = {}
GuildOS.Tickets = Tickets

Tickets.KINDS = { "question", "concern", "idea" }
Tickets.SUBJECT_MAX = 100        -- the site's SUBJECT_MAX
Tickets.BODY_MAX = 1500          -- the site's BODY_MAX
Tickets.WAIT_MAX = 5             -- written in the last KEEP (the site keeps its own limits)
Tickets.KEEP = 2 * 86400         -- kept for the companion's upload this long, then dropped
Tickets.LINES_MAX = 30           -- the site keeps 30 lines

-- The game's language as Discord names it: the site reads the member's language from it (its DM's words).
local DISCORD_LOCALE = {
    ptBR = "pt-BR", ptPT = "pt-BR", enUS = "en-US", enGB = "en-GB", esES = "es-ES", esMX = "es-419",
    deDE = "de", frFR = "fr", ruRU = "ru", koKR = "ko", zhCN = "zh-CN", zhTW = "zh-TW",
}

----------------------------------------------------------------------
-- Pure (tools/tickets.lua)
----------------------------------------------------------------------
function Tickets.IsKind(v)
    for _, k in ipairs(Tickets.KINDS) do if v == k then return true end end
    return false
end

--- `s` cut after `max` characters (UTF-8, as the site counts them), never inside one.
function Tickets.Cut(s, max)
    local n, i = 0, 1
    while i <= #s do
        local b = s:byte(i)
        local len = b < 0x80 and 1 or b >= 0xF0 and 4 or b >= 0xE0 and 3 or b >= 0xC0 and 2 or 1
        if n == max then return s:sub(1, i - 1) end
        n, i = n + 1, i + len
    end
    return s
end

--- The game's escapes undone and the text tidied: "||" is a typed bar, other escapes (colours, links, textures)
--- are dropped, control characters go, blank lines at the ends go, at most LINES_MAX lines. `oneLine` joins the
--- lines with a space. At most `max` characters.
function Tickets.Tidy(text, max, oneLine)
    if type(text) ~= "string" then return "" end
    local s = text:gsub("\r\n?", "\n")
    -- A typed bar comes as "||": kept aside first, so no escape pattern starts on its second half.
    s = s:gsub("||", "\1")
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", "")
    s = s:gsub("|", ""):gsub("\1", "|")
    s = s:gsub("[%z\2-\9\11-\31\127]", "")
    local lines = {}
    for line in (s .. "\n"):gmatch("(.-)\n") do
        line = line:gsub("%s+$", "")
        lines[#lines + 1] = line
    end
    while #lines > 0 and not lines[1]:find("%S") do table.remove(lines, 1) end
    while #lines > 0 and not lines[#lines]:find("%S") do table.remove(lines) end
    for i = #lines, Tickets.LINES_MAX + 1, -1 do lines[i] = nil end
    s = oneLine and table.concat(lines, " "):gsub("%s+", " ") or table.concat(lines, "\n")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    return (Tickets.Cut(s, max):gsub("%s+$", ""))
end

--- Why a ticket cannot be sent, or nil: "kind", "subject", "body" or "many" (`waiting` already waiting).
function Tickets.Refusal(kind, subject, body, waiting)
    if not Tickets.IsKind(kind) then return "kind" end
    if subject == "" then return "subject" end
    if body == "" then return "body" end
    if (waiting or 0) >= Tickets.WAIT_MAX then return "many" end
    return nil
end

--- A new id of ours: "g:" and 1 to 38 of [A-Za-z0-9_-] (the site checks the same).
function Tickets.NewId(t)
    return string.format("g:%x-%04x%04x", t, math.random(0, 0xFFFF), math.random(0, 0xFFFF))
end

function Tickets.LocaleTag(gameLocale)
    return DISCORD_LOCALE[gameLocale or ""] or "en-US"
end

----------------------------------------------------------------------
-- The store
----------------------------------------------------------------------
local function now() return GetServerTime() end
local function myKey() return GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName()) end

local function store()
    GuildOS.db.tickets = GuildOS.db.tickets or {}
    return GuildOS.db.tickets
end

--- The tickets written in the last KEEP, the oldest first (this client cannot tell which ones went up already).
function Tickets:Waiting()
    local out = {}
    for _, t in pairs(GuildOS.db and GuildOS.db.tickets or {}) do out[#out + 1] = t end
    table.sort(out, function(a, b) return a.at < b.at end)
    return out
end

--- Writes a ticket for the officers. The ticket, or nil and why: "guild", "kind", "subject", "body" or "many".
function Tickets:Send(kind, subject, body)
    if not (GuildOS.IsOnGuildDB and GuildOS:IsOnGuildDB()) then return nil, "guild" end
    self:Prune()
    subject = Tickets.Tidy(subject, self.SUBJECT_MAX, true)
    body = Tickets.Tidy(body, self.BODY_MAX, false)
    local why = Tickets.Refusal(kind, subject, body, #self:Waiting())
    if why then return nil, why end
    local t = now()
    local item = { id = Tickets.NewId(t), key = myKey(), kind = kind, subject = subject, body = body, at = t,
                   locale = Tickets.LocaleTag(GetLocale and GetLocale() or nil) }
    store()[item.id] = item
    -- The export warmed up earlier this session is built again, or the ticket waits for another session's.
    if GuildOS.Companion and GuildOS.Companion.MarkChanged then GuildOS.Companion:MarkChanged() end
    return item
end

--- Drops what waited longer than KEEP. The number dropped.
function Tickets:Prune(t)
    local s = GuildOS.db and GuildOS.db.tickets
    if not s then return 0 end
    t = t or now()
    local n = 0
    for id, item in pairs(s) do
        if type(item) ~= "table" or type(item.at) ~= "number" or item.at < t - self.KEEP then s[id] = nil; n = n + 1 end
    end
    return n
end

----------------------------------------------------------------------
-- Up to the site (GOSCOMP1.tickets)
----------------------------------------------------------------------
--- The tickets written on this client, the oldest first. The site takes each id once, and only for characters
--- of the Discord person who uploads, so the officer export and the member's own pack carry the same list.
function Tickets:ForExport()
    self:Prune()
    local out = {}
    for _, item in ipairs(self:Waiting()) do
        out[#out + 1] = { id = item.id, key = item.key, kind = item.kind, subject = item.subject, body = item.body,
                          at = item.at, locale = item.locale }
    end
    if #out == 0 then return nil end
    return out
end

function Tickets:Initialize()
    store()
    self:Prune()
end
