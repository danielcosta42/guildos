----------------------------------------------------------------------
-- Guild OS - The alliance, the GreenWall way (issue #348)
--
-- Modelled on GreenWall (AIE-Guild/GreenWall, the base of Greenwall Forever),
-- because it works without anybody in particular being online:
--
--   * ONE CODE, THE SAME IN EVERY GUILD of the alliance:
--
--         GOS=TAG:key
--
--     An officer of each guild pastes it once in Officers' Room > Alliance (or,
--     later, guildos.me sends it through the companion). It is NOT
--     sent between guilds: nobody has to be an ambassador. It lives in the
--     PUBLIC NOTE OF THE GUILD MASTER, which the server hands every member
--     with the roster, so a member gets it with nobody else online at all
--     (issue #431). It is 27 bytes at most, so it fits the note's 31. The old
--     form with the guilds listed (GOS=TAG:key:Guilda A;Guilda B) is still
--     read; the short one lists none: who holds the key IS the alliance, and
--     the guilds are the ones heard on the channel (Heard).
--     It is also the addon's own data (db.allianceLink), handed to the guild
--     over the GUILD channel (SyncService "allylink") for a client that cannot
--     write the note: an officer's "set" reaches whoever is online,
--     anybody who logs in asks ("ask") and is answered by any guildmate that
--     holds it ("have"), and an ask from somebody holding a NEWER copy makes
--     the others ask back, so a holder logging in hands it on too.
--     The newest revision wins, and a removal is kept as one, so an old copy
--     never brings the alliance back. Only an officer authors it: "set" is an
--     officer write, and a relayed copy counts only when the officer it names
--     is an officer on the roster.
--
--   * ONE HIDDEN CHANNEL WITH A PASSWORD, named from the code: "GOSA" .. TAG ..
--     six base-36 characters of the key's hash (ChannelNameFor), the key its
--     password. Every member joins it and it is taken out of every chat frame.
--     A new key is a new channel: the clients of a guild that was removed are
--     left alone in the old one, reading nobody (audit #448). Every guild of
--     the alliance derives the same name from the same code, pasted or the
--     site's. Clients from before this naming (GOSA .. TAG alone) do not meet
--     the new ones: the guilds of an alliance update together.
--
--   * EVERY MEMBER CARRIES THEIR OWN WORDS. When the player presses Enter on
--     a line of /g, their own client says it on the channel too, inside the
--     same key press (Compat.HookChatSend), which is the only moment the game
--     lets an addon say anything on a channel. No bridge, no whisper, no
--     route: whoever is online hears whoever is online.
--
--   * WHO RECEIVES IT DRAWS IT AS /g. The line goes through the chat frame's
--     own handler as CHAT_MSG_GUILD (Compat.ReplayChatEvent): same colour,
--     same timestamp, same name link and class colour, the speaker's guild as
--     a tag in front. With a chat addon that draws its own window
--     (Chattynator, Ellesmere Chat) it is printed plain where that addon
--     reads the game's frames, or in the window the player picked
--     (Link.DrawGuildLine, #540).
--
-- On the channel a line is "<kind><code> <guild># <text>" (protocol 2, #449): kind g for /g, a for the
-- alliance room (Modules/AllianceChat.lua), code the speaker's guild's three characters (Code), then the
-- speaker's guild by name, so every client names it even with no directory and no list. The name
-- counts only when its code is the line's. Protocol 1, "<kind><code> <text>" with kind G or A, is still read
-- (its guild named by the list, the directory or the guilds heard). The speaker is the channel's
-- sender, which nobody can forge.
--
-- WHERE THE CODE COMES FROM, strongest first (alianca.md §3.2, §3.3):
--   1. guildos.me's, in the companion's GOSGILD1 (`alliance.code`, SiteCode). It
--      is never written into the guild's copy, the note or the sync: it is in
--      force while the site says so, on every client the companion feeds, and
--      the last one the site gave is remembered (db.allianceLinkSite) so a login
--      before the block is readable does not drop it. A block that is read and
--      names no alliance ends it (the guild left, was removed, or the alliance
--      was dissolved): the channel is left, and the guild's own copy comes back
--      into force only when it is ANOTHER code an officer pasted, never that
--      same dead code (db.allianceLinkSiteGone) until an officer pastes it again
--      — on the client whose own block saw it end. An end relayed by an officer
--      never touches a pasted or note copy.
--      Members without the companion get it from the guild (SyncService
--      "allylink" "site"): only an officer whose own client reads it in its
--      GOSGILD1 sends it, the sync takes it from officers only, and it is
--      checked again on receipt. The highest key version wins; the end ("gone",
--      naming the dead code) travels the same way. A member's client treats a
--      relayed code as the site's, and its own block, when it has one, over any
--      relay. Never into the GM's note: it stays the site's copy.
--   2. the guild's own copy (db.allianceLink): pasted by an officer, or read
--      from the guild master's note, the newest revision winning between the two
--      as always (an officer's save writes the note too, so they agree).
-- A new key, or a code that is gone, leaves the channel this character joined
-- with the old one (LeaveStale), recorded per character since channels are.
--
-- This is the chat only. The alliance's members, crafters, raids and bans come
-- from guildos.me through the companion (specs/salao/alianca.md); nothing goes
-- between guilds by whisper any more (audit #448).
--
-- WHAT FLOWS, the leader's switches (site spec 123): GOSGILD1.alliance.share says, for this guild, whether it
-- sends and whether it receives each item (Link.ReadShare, Link:Shares). Here: the /g is said on the channel only
-- when chat.send, an ally's /g shown only when chat.recv, and the same for the room with room.*; Modules/Alliance.lua
-- shows GOSALLY1's directory, crafters and open raids only when their recv is on (GOSALLY1 itself is read as
-- before: the site already filters what the others send); Modules/AllianceMap.lua sends this client's position on
-- the channel when map.send and draws allies in the same zone when map.recv. A pasted code, or an old site's block
-- with no `share`, is the chat and the room both ways and nothing else. The shared bans keep coming in
-- GOSGILD1.allianceBans, already filtered by the site (BanList reads them). The candidate pool lives on the site
-- (Applications, "referred by", a /ginvite line to copy) and never reaches the game.
--
-- HONEST LIMITS, the same as GreenWall's: who does not run Guild OS does not
-- see the other guilds; the key is readable by every member of every guild in
-- it; a line sent by a macro does not cross, since no key was pressed.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local ADDON_FOLDER = type((...)) == "string" and (...) or nil   -- the addon's folder, as the game loads it
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local Link = {}
GuildOS.AllianceLink = Link
local L = GuildOS.L

Link.DIRECTIVE  = "GOS="
Link.MAX_GUILDS = 16
Link.KEY_LEN    = 10
Link.MAX_LINE   = 255     -- what the game sends in one line of chat
Link.ASK_DELAY  = 12      -- seconds after login before asking the guild for the code
Link.ANSWER_MAX = 4       -- seconds a holder waits before answering, so one answers, not all
Link.NOTE_MAX   = 31      -- what the game keeps of a public note
Link.ASK_GAP    = 30      -- seconds between two asks of ours, however many ask us back
Link.NOTE_BY    = "guild master note"   -- the author of a copy read from the GM's note
Link.LEARN_TTL  = 30 * 86400   -- a guild nobody heard from in 30 days is forgotten

Link.stats = { sent = 0, heard = 0, shown = 0, dropped = 0 }

local function shortName(name)
    local s = tostring(name or "")
    return (Ambiguate and Ambiguate(s, "short")) or s
end

-- A channel sender as this client names them (#449): on WoW: Forever the roster's "First Surname" (the channel says
-- "First-Surname": SenderName), elsewhere the name without this client's own realm and with anybody else's, so a
-- cross-realm speaker reads "Bob-Other" and a whisper to them reaches them.
local function bare(s) return (tostring(s or ""):gsub("[%s%-']", ""):lower()) end
function Link.Speaker(author)
    if type(author) ~= "string" then return "" end
    local c = GuildOS.Client
    if c and c.has and c.has.surnames then
        -- "First-Sur-Name": the first hyphen is the surname's space, the rest of it is the surname's own hyphen
        -- unless it is this client's realm (#449). A name with a space is the roster's already.
        local first, rest = author:match("^([^%s%-]+)%-(.+)$")
        if not first then return GuildOS:SenderName(author) or author end
        local sur, tail = rest:match("^(.-)%-([^%-]+)$")
        if sur and sur ~= "" and (bare(tail) == bare(GetRealmName and GetRealmName())
                                  or bare(tail) == bare(GetNormalizedRealmName and GetNormalizedRealmName())) then
            rest = sur
        end
        return first .. " " .. rest
    end
    local name, realm = author:match("^([^-]+)%-(.+)$")
    if not name then return author end
    local mine = (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName and GetRealmName()
    if bare(realm) == bare(mine) or bare(realm) == bare(GetRealmName and GetRealmName()) then return name end
    return author
end

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

----------------------------------------------------------------------
-- Pure. Pinned by tools/alliance-link.lua
----------------------------------------------------------------------

-- A guild's three-character code on the channel. Every client computes the
-- same one from the name (Alliance.Hash is part of the protocol).
local B36 = "0123456789abcdefghijklmnopqrstuvwxyz"
function Link.Code(guildName)
    local n = GuildOS.Alliance.Hash(tostring(guildName or "")) % 46656
    local out = ""
    for _ = 1, 3 do
        local d = n % 36
        out = B36:sub(d + 1, d + 1) .. out
        n = (n - d) / 36
    end
    return out
end

-- The configuration in a text, or nil. Only the first GOS= counts, anywhere
-- in a line (a note may hold other words). The short form names no guild
-- (`open`): the guilds are learned. The listed form is refused whole when two
-- names hash alike, since the lines of one would show under the other.
function Link.Parse(text)
    if type(text) ~= "string" then
        return nil
    end
    for line in (text .. "\n"):gmatch("([^\r\n]*)[\r\n]") do
        local at = line:find(Link.DIRECTIVE, 1, true)
        local tag, key, rest
        if at then
            tag, key, rest = line:sub(at):match("^GOS=([%w]+):([%w]+)(.*)$")
        end
        if tag then
            tag = GuildOS.Alliance.NormalizeTag(tag)
            if tag == "" or #key < 4 then
                return nil
            end
            local list = rest:match("^:(.+)$")
            local guilds, codes, order = {}, {}, {}
            if not list then
                local short = Link.DIRECTIVE .. tag .. ":" .. key
                return { tag = tag, key = key, guilds = guilds, codes = codes, order = order,
                         line = short, open = true }
            end
            for name in (list .. ";"):gmatch("([^;]*);") do
                name = trim(name)
                if name ~= "" and not guilds[name] and #order < Link.MAX_GUILDS then
                    local code = Link.Code(name)
                    if codes[code] then
                        return nil
                    end
                    guilds[name], codes[code] = code, name
                    order[#order + 1] = name
                end
            end
            if #order < 2 then
                return nil
            end
            return { tag = tag, key = key, guilds = guilds, codes = codes, order = order,
                     line = trim(line:sub(at)) }
        end
    end
    return nil
end

-- The line for a configuration: the short form, unless guilds are named.
function Link.Build(tag, key, guilds)
    local out = Link.DIRECTIVE .. GuildOS.Alliance.NormalizeTag(tag) .. ":" .. tostring(key)
    if type(guilds) == "table" and #guilds > 0 then
        out = out .. ":" .. table.concat(guilds, ";")
    end
    return out
end

-- Pure. The hidden channel of a code: letters and digits only (the game refuses "-" in a channel name), 4 + 12 + 6
-- = 22 characters at most, under the 31 the game keeps of a channel's name.
Link.CHANNEL_HASH_LEN = 6
function Link.ChannelNameFor(tag, key)
    local n = GuildOS.Alliance.Hash("chan\0" .. tostring(key or ""))
    local out = ""
    for _ = 1, Link.CHANNEL_HASH_LEN do
        local d = n % 36
        out = B36:sub(d + 1, d + 1) .. out
        n = (n - d) / 36
    end
    return "GOSA" .. GuildOS.Alliance.NormalizeTag(tag) .. out
end

function Link.NewKey()
    local out = {}
    for i = 1, Link.KEY_LEN do
        local d = math.random(1, 62)
        out[i] = ("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"):sub(d, d)
    end
    return table.concat(out)
end

-- Pure. The code in a public note, or nil.
function Link.NoteLine(note)
    local cfg = Link.Parse(note)
    return cfg and cfg.open and cfg.line or nil
end

-- Pure. A public note with `line` in it: the old code replaced, the rest of the
-- note kept while it fits the 31 bytes, dropped when it does not; taken out
-- when `line` is nil.
function Link.WithNoteLine(note, line)
    local rest = trim((tostring(note or ""):gsub("GOS=[%w]+:[%w]+", "")):gsub("%s+", " "))
    if not line then
        return rest
    end
    if rest ~= "" and #rest + 1 + #line <= Link.NOTE_MAX then
        return rest .. " " .. line
    end
    return line
end

-- What only who read the key can say about `name`. Carried by the data ops.
function Link.Proof(key, name)
    return string.format("%08x", GuildOS.Alliance.Hash(tostring(key) .. "\0" .. shortName(name):lower()))
end

-- The protocol of the lines this client says (#449). 2 carries the speaker's guild by name.
Link.PROTO = 2
Link.NAME_MAX = 48   -- bytes of a guild's name on the wire (the game's 24 letters, in UTF-8)

-- Pure. Whether `guild` can ride a protocol 2 line: one line of text, no "#", 1 to NAME_MAX bytes.
function Link.WireName(guild)
    if type(guild) ~= "string" or guild == "" or #guild > Link.NAME_MAX or guild:find("[#|%c]") then return nil end
    if guild:match("^%s") or guild:match("%s$") then return nil end
    return guild
end

-- The frame in front of a line's text: "g" .. code .. " " .. guild .. "# " (protocol 2), or protocol 1's
-- "G" .. code .. " " when there is no guild name to carry.
local function frame(kind, code, guild)
    local name = Link.WireName(guild)
    if name then return kind:lower() .. code .. " " .. name .. "# " end
    return kind:upper() .. code .. " "
end

-- A line on the channel: kind, guild code, text, and the speaker's guild when given (protocol 2).
function Link.Encode(kind, code, text, guild)
    return GuildOS:CutBytes(frame(kind, code, guild) .. tostring(text or ""), Link.MAX_LINE)
end

-- Pure. Where a cut at byte `at` of `s` falls inside an item, spell or other link (|c..|H..|h[..]|h|r): the byte
-- before that link starts, so a link is never split between two lines (a broken link is refused by the server and
-- the line lost). `at` itself when it is not inside one.
function Link.LinkSafeCut(s, at)
    local pos = 1
    while true do
        local a, b = s:find("|c%x%x%x%x%x%x%x%x|H.-|h.-|h|r", pos)
        if not a or a > at then return at end
        if at < b then return a - 1 end
        pos = b + 1
    end
end

-- Pure. The channel lines for one line of text: the frame costs up to 5 + the guild's name, so a line of /g
-- near the game's 255 used to lose its end (issue #431). The rest goes in a second line, cut on a UTF-8
-- boundary and never inside a link, inside the same key press.
Link.MAX_PARTS = 3
function Link.Split(kind, code, text, guild)
    local out, rest = {}, tostring(text or "")
    local room = Link.MAX_LINE - #frame(kind, code, guild)
    while rest:match("%S") and #out < Link.MAX_PARTS do
        local piece = GuildOS:CutBytes(rest, room)
        if #rest > #piece then
            -- Prefer the last space, so a word is not split in two.
            local at = piece:match("^.*()%s")
            if at and at > room / 2 then piece = piece:sub(1, at - 1) end
            local safe = Link.LinkSafeCut(rest, #piece)
            if safe > 0 then piece = rest:sub(1, safe) end
        end
        out[#out + 1] = Link.Encode(kind, code, piece, guild)
        rest = rest:sub(#piece + 1):gsub("^%s+", "")
    end
    return out
end

-- Pure. A channel line: kind ("G" or "A"), code, text, the guild it names (protocol 2) and the protocol; nil
-- when it is not one of ours.
function Link.Decode(msg)
    if type(msg) ~= "string" then
        return nil
    end
    local kind, code, guild, text = msg:match("^([ga])(%w%w%w) ([^#]+)# (.+)$")
    if kind and Link.WireName(guild) then
        return kind:upper(), code, text, guild, 2
    end
    kind, code, text = msg:match("^([GA])(%w%w%w) (.+)$")
    if kind then return kind, code, text, nil, 1 end
    return nil
end

----------------------------------------------------------------------
-- The configuration in force
----------------------------------------------------------------------
-- What this guild holds: { line, rev, by }. `line` nil is a removal, kept
-- with its revision.
function Link:Store()
    GuildOS.db.allianceLink = GuildOS.db.allianceLink or { rev = 0 }
    return GuildOS.db.allianceLink
end

-- Pure. GOSGILD1's `alliance` as the site sends it ({ code, name, version }), held to its shape since the
-- inbox is untrusted: the code exactly ^GOS=[A-Z0-9]{1,12}:[A-Za-z0-9]{10}$ (the short form, no list), the name
-- one line of 2 to 48 characters with no bar, the version a whole number from 1. { line, name, version } or nil.
function Link.ReadSiteCode(v)
    if type(v) ~= "table" or type(v.code) ~= "string" or #v.code > 27 then return nil end
    local tag, key = v.code:match("^GOS=([A-Z0-9]+):([A-Za-z0-9]+)$")
    if not tag or #tag > GuildOS.Alliance.TAG_MAX or #key ~= Link.KEY_LEN then return nil end
    local version = v.version
    if type(version) ~= "number" or version ~= math.floor(version) or version < 1 or version > 2147483647 then
        return nil
    end
    local name = type(v.name) == "string" and not v.name:find("[|\r\n]") and GuildOS:SanitizeUserText(v.name, 144) or ""
    if GuildOS:Utf8Len(name) < 2 or GuildOS:Utf8Len(name) > 48 then return nil end
    -- The leader's switches (site spec 123), additive: a block without them (or with a broken `share`) reads as an
    -- old site's, and the code itself stands either way.
    -- `at`: when the block that named it was written (GuildOS.Finite), to order two reads of the same code (#449).
    local at = GuildOS.Finite and GuildOS.Finite(v.at) or nil
    -- The code before the last key turn (guildos-web specs/156 §4), additive: one out of shape is left out, never
    -- the block.
    local prev = Link.ReadPrev(v.prev)
    if prev and prev.line == v.code then prev = nil end
    return { line = v.code, name = name, version = version, share = Link.ReadShare(v.share), at = at, prev = prev,
             guilds = Link.ReadSiteGuilds(v.guilds), leader = Link.ReadGuildName(v.leader),
             items = Link.ReadItems(v.items), leadOffer = v.leadOffer == true or nil }
end

-- Pure. A guild's name as the site sends it: one line of 1 to 64 characters with no bar, or nil.
function Link.ReadGuildName(v)
    if type(v) ~= "string" or v:find("[|%c]") then return nil end
    local n = GuildOS:Utf8Len(v)
    if n < 1 or n > 64 then return nil end
    return v
end

-- Pure. GOSGILD1's `alliance.guilds` (the live guilds, the leader first, at most MAX_GUILDS) as { { name, self? } }:
-- an entry out of shape is passed over alone; nil when there is no list.
function Link.ReadSiteGuilds(v)
    if type(v) ~= "table" then return nil end
    local out = {}
    for i = 1, math.min(#v, Link.MAX_GUILDS) do
        local g = v[i]
        local name = type(g) == "table" and Link.ReadGuildName(g.name) or nil
        -- `short`: the name the guild chose for the chat (#685); one out of shape is passed over, never the guild.
        if name then out[#out + 1] = { name = name, self = g.self == true or nil, short = GuildOS.Alliance.ReadShort(g.short) } end
    end
    return out
end

-- Pure. GOSGILD1's `alliance.items` (what the leader turned on for the whole alliance, guildos-web specs/156 §6):
-- { [item] = bool } for every known item, or nil when it is absent or one of them is not a boolean.
function Link.ReadItems(v)
    if type(v) ~= "table" then return nil end
    local out = {}
    for _, item in ipairs(Link.SHARE_ITEMS) do
        if type(v[item]) ~= "boolean" then return nil end
        out[item] = v[item]
    end
    return out
end

-- Pure. GOSGILD1's `alliance.prev` ({ code, until }, guildos-web specs/156 §4): the code before the last key turn,
-- listened on (never spoken on) until `until`, in seconds. { line, till } held to the code's own shape, or nil.
function Link.ReadPrev(v)
    if type(v) ~= "table" or type(v.code) ~= "string" or #v.code > 27 then return nil end
    local tag, key = v.code:match("^GOS=([A-Z0-9]+):([A-Za-z0-9]+)$")
    if not tag or #tag > GuildOS.Alliance.TAG_MAX or #key ~= Link.KEY_LEN then return nil end
    local till = v["until"]
    if type(till) ~= "number" or till ~= math.floor(till) or till < 1 or till > 4294967295 then return nil end
    return { line = v.code, till = till }
end

-- Pure. Two `prev` as ReadPrev gives them, compared (nil is none).
function Link.SamePrev(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == nil and b == nil end
    return a.line == b.line and a.till == b.till
end

----------------------------------------------------------------------
-- What the alliance shares (site spec 123): GOSGILD1.alliance.share
----------------------------------------------------------------------
-- Each item as the leader set it on guildos.me, for THIS guild: whether it sends it and whether it receives it. An
-- item flows from guild A to guild B when the leader turned it on, A sends and B receives; the site already sends
-- { send = false, recv = false } for an item the leader turned off, so this client only reads its own guild's two.
--   chat       the shared /g (relayed into the channel / shown as /g)
--   room       the alliance room (Modules/AllianceChat.lua)
--   raids, directory, crafters   GOSALLY1's open raids, members and their recipes (the site filters what the
--              others send; this client shows them only when it receives them)
--   map        positions on the world map, same zone only (Modules/AllianceMap.lua)
--   bans       the alliance's bans: they come in GOSGILD1.allianceBans, which the site already filters by this
--              switch; nothing more to gate here
--   candidates the shared candidate pool: it lives on the site (Applications, "referred by"), never in game
-- With no `share` (an old site) or a pasted code, the chat and the room go both ways and nothing else does.
Link.SHARE_ITEMS = { "chat", "room", "raids", "directory", "crafters", "candidates", "bans", "map" }
Link.SHARE_DEFAULT = {
    chat = { send = true, recv = true }, room = { send = true, recv = true },
    raids = { send = false, recv = false }, directory = { send = false, recv = false },
    crafters = { send = false, recv = false }, candidates = { send = false, recv = false },
    bans = { send = false, recv = false }, map = { send = false, recv = false },
}

-- Pure. `share` as the site sent it, held to its shape (the inbox is untrusted): a table of the known items, each a
-- table of `send` and `recv`, true only when they are the boolean true; unknown keys ignored; a known item that is
-- missing reads as off (a partial block). Nil (treat as absent: the defaults) when `share` is not a table, or a
-- known item is there and is not a table.
function Link.ReadShare(share)
    if type(share) ~= "table" then return nil end
    local out = {}
    for _, item in ipairs(Link.SHARE_ITEMS) do
        local v = share[item]
        if v ~= nil and type(v) ~= "table" then return nil end
        out[item] = { send = v ~= nil and v.send == true, recv = v ~= nil and v.recv == true }
    end
    return out
end

-- Pure. A share as a short string (two of "0"/"1" per item, send then recv, in SHARE_ITEMS' order), to compare two.
function Link.ShareKey(share)
    if type(share) ~= "table" then return "" end
    local out = {}
    for i, item in ipairs(Link.SHARE_ITEMS) do
        local v = type(share[item]) == "table" and share[item] or {}
        out[i] = (v.send == true and "1" or "0") .. (v.recv == true and "1" or "0")
    end
    return table.concat(out)
end

-- The switches in force: the site's for the site's code (this client's block, or an officer's relay of it), the
-- defaults for a pasted code, an old site's block, or no alliance at all.
function Link:Share()
    local cfg = self:Config()
    local site = cfg and cfg.site and GuildOS.db and GuildOS.db.allianceLinkSite
    local s = type(site) == "table" and site.share or nil
    if type(s) ~= "table" then return Link.SHARE_DEFAULT end
    if self._shareOf ~= s then self._shareOf, self._share = s, Link.ReadShare(s) or Link.SHARE_DEFAULT end
    return self._share
end

-- Whether this guild sends ("send") or receives ("recv") `item` now.
function Link:Shares(item, dir)
    local v = self:Share()[item]
    return v ~= nil and v[dir] == true
end

-- For the screens: the items this guild sends and receives, in SHARE_ITEMS' order, never "candidates" (it lives on
-- the site). Two lists of item names.
function Link:ShareLists()
    local sends, recvs = {}, {}
    for _, item in ipairs(Link.SHARE_ITEMS) do
        if item ~= "candidates" then
            if self:Shares(item, "send") then sends[#sends + 1] = item end
            if self:Shares(item, "recv") then recvs[#recvs + 1] = item end
        end
    end
    return sends, recvs
end

-- The site's code as the companion's block says it now: (code) when it names one, (false) when a block was read
-- and names none, (nil) when there is no block to read (no inbox, the companion off, another guild's, a week
-- old, or a field that is not the contract's, which is read as saying nothing rather than as an end).
function Link:SiteCode()
    local I = GuildOS.CompanionImport
    local block = I and I.GuildBlock and I:GuildBlock()
    if type(block) ~= "table" then return nil end
    if block.alliance == nil then return false end
    local site = Link.ReadSiteCode(block.alliance)
    -- The block's own time: an officer whose block is older than what a member holds never sets it back (#449).
    if site then site.at = GuildOS.Finite and GuildOS.Finite(block.at) or nil end
    return site
end

-- Brings the remembered site code up to the block's. True when it changed (and _Changed ran).
function Link:SyncSite()
    if not GuildOS.db or not GuildOS:StillOnGuildDB() then return false end
    local site = self:SiteCode()
    if site == nil then return false end
    local held = GuildOS.db.allianceLinkSite
    if site then
        if held and held.line == site.line and held.name == site.name and held.version == site.version
           and Link.ShareKey(held.share) == Link.ShareKey(site.share) and Link.SamePrev(held.prev, site.prev) then
            -- This client's own block names it now: no longer only a relay's, so its end is told (SyncSite).
            if held.relayed then held.relayed = nil end
            -- What only the screen reads (the guilds, the leader, the leader's items, an offer of the lead) changes
            -- with no new key: taken as it is, the channel untouched.
            held.guilds, held.leader, held.items, held.leadOffer = site.guilds, site.leader, site.items, site.leadOffer
            return false
        end
        GuildOS.db.allianceLinkSite = site
        Link.ForgetGone()
    else
        if not held then return false end
        GuildOS.db.allianceLinkSite = nil
        -- A code this client only had from an officer's relay: dropped here, never told to the guild as an end. A
        -- block that never named it cannot say it ended (it may be older than the alliance: audit #448 review).
        if held.relayed then
            self:_Changed()
            return true
        end
        -- Seen to end by this client's own block: the only end it ever tells the guild (PublishSite), and the only
        -- one that also keeps the same code in the guild's own copy (the GM's note) from coming back.
        GuildOS.db.allianceLinkSiteGone, GuildOS.db.allianceLinkSiteGoneV = held.line, held.version
        GuildOS.db.allianceLinkSiteGoneOwn, GuildOS.db.allianceLinkSiteGoneAt = true, GetServerTime()
    end
    self:_Changed()
    self:PublishSite()
    self:SiteToNote()
    return true
end

-- The record of the site code that ended, cleared by a new one and by an officer's own paste.
function Link.ForgetGone()
    local db = GuildOS.db
    if db then
        db.allianceLinkSiteGone, db.allianceLinkSiteGoneV, db.allianceLinkSiteGoneOwn, db.allianceLinkSiteGoneAt = nil, nil, nil, nil
    end
end

-- An officer whose own client reads the site's block tells the guild what it says: the code, or the end of the one
-- this client's own block saw end (never a code somebody asked about: audit #448 review). Nobody else ever sends it
-- (the sync takes "site" from officers only).
Link.GONE_TELL = 30 * 86400
function Link:PublishSite()
    if not (GuildOS.SyncService and GuildOS:IsOfficer() and GuildOS:StillOnGuildDB()) then return false end
    local site = self:SiteCode()
    if site == nil then return false end
    if site then
        -- `share = false` when the site sends none: "the defaults", unlike a 2.2 officer's relay, which has no field
        -- at all (and says nothing of the switches). `at`: the block's time, so an older read never wins.
        GuildOS.SyncService:Publish("allylink", "site", { line = site.line, name = site.name, version = site.version,
            share = site.share or false, at = site.at,
            prev = site.prev and { code = site.prev.line, ["until"] = site.prev.till } or nil }, { priority = "ALERT" })
        return true
    end
    local db = GuildOS.db
    if type(db.allianceLinkSiteGone) ~= "string" or not db.allianceLinkSiteGoneOwn then return false end
    -- An end is told for GONE_TELL seconds: long enough for every member's client to log in once.
    if GetServerTime() - (tonumber(db.allianceLinkSiteGoneAt) or 0) > Link.GONE_TELL then return false end
    GuildOS.SyncService:Publish("allylink", "site", { gone = db.allianceLinkSiteGone, version = db.allianceLinkSiteGoneV },
        { priority = "ALERT" })
    return true
end

-- The site's code relayed by an officer of the guild. Never over this client's own block; checked as the block's
-- is (ReadSiteCode); an older key version, or the code the site ended at a version not above the end's, never
-- replaces what is held. An end ends only the SITE code held here that it names: never a pasted code or the GM
-- note's, and nothing at all when no site code is held.
function Link:_TakeSite(d, sender)
    self._siteHeard = (GetTime and GetTime()) or 0
    local db = GuildOS.db
    if type(d) ~= "table" or not db or not GuildOS:StillOnGuildDB() then return false end
    if type(sender) ~= "string" or not GuildOS:IsOfficerByName(sender) then return false end
    if self:SiteCode() ~= nil then return false end   -- this client reads the site itself
    local held = db.allianceLinkSite
    if d.gone ~= nil then
        if type(d.gone) ~= "string" or not held or held.line ~= d.gone then return false end
        -- The end carries the key version it ended; one without, or of an older version, ends nothing.
        if type(d.version) ~= "number" or d.version < held.version then return false end
        db.allianceLinkSite = nil
        db.allianceLinkSiteGone, db.allianceLinkSiteGoneV, db.allianceLinkSiteGoneOwn = d.gone, held.version, nil
        self:_Changed()
        return true
    end
    local site = Link.ReadSiteCode({ code = d.line, name = d.name, version = d.version, share = d.share, at = d.at,
                                     prev = d.prev })
    if not site then return false end
    local same = held and held.line == site.line and held.name == site.name and held.version == site.version
    -- A relay with no share field at all (a 2.2 officer's, which never carried one) says nothing of the switches:
    -- for the very code held, the switches held stand. `false` (a 2.3 officer whose site sends none) is the defaults.
    -- A share it cannot read is treated the same: only an explicit `false` brings the defaults back.
    if same and d.share ~= false and site.share == nil then
        site.share = held.share
    end
    -- Two officers' reads of the same code: the older block never sets back what a newer one gave (#449).
    if same and site.at and held.at and site.at < held.at then return false end
    if site.line == db.allianceLinkSiteGone and site.version <= (tonumber(db.allianceLinkSiteGoneV) or math.huge) then
        return false
    end
    if held and (site.version < held.version
                 or (held.line == site.line and held.name == site.name and held.version == site.version
                     and Link.ShareKey(held.share) == Link.ShareKey(site.share)
                     and Link.SamePrev(held.prev, site.prev))) then
        return false
    end
    site.relayed = true   -- not this client's own block's: SyncSite never relays its end
    db.allianceLinkSite = site
    self:_Changed()
    return true
end

-- Somebody asked (at their login): an officer whose block says otherwise than what they hold answers, after a
-- moment, unless another officer answered first. `held` is the site code the asker holds ("" for none), `heldShare`
-- the key of the switches it holds with it (Link.ShareKey; nil from a 2.2 asker, which never sends one: the code
-- alone is compared for it, as before). The same code under other switches is answered too: a member without the
-- companion would keep the old ones (the shared /g still on) until the code itself changed.
function Link:_AnswerSite(held, heldShare)
    if not (GuildOS.SyncService and GuildOS:IsOfficer() and GuildOS:StillOnGuildDB()) then return end
    local site = self:SiteCode()
    if site == nil then return end
    held = type(held) == "string" and held or ""
    if site and held == site.line
       and (type(heldShare) ~= "string" or heldShare == Link.ShareKey(site.share)) then
        return
    end
    -- An end only for the very code this officer's own block saw end: an asker names whatever it likes, and a
    -- block that says nothing of alliances (none, or a stale one) is not the end of somebody else's code.
    local db = GuildOS.db
    if not site and not (held ~= "" and held == db.allianceLinkSiteGone and db.allianceLinkSiteGoneOwn) then return end
    local asked = (GetTime and GetTime()) or 0
    self._siteHeard = nil
    GuildOS.Compat.After(math.random() * self.ANSWER_MAX, function()
        if (self._siteHeard or -1) >= asked then return end
        self:PublishSite()
    end)
end

-- Whether the code in force is the site's.
function Link:FromSite()
    local cfg = self:Config()
    return cfg ~= nil and cfg.site == true
end

function Link:Config()
    -- The db is the guild's the character logged in with: one that changed guild since holds another guild's code,
    -- which is not in force here (#471). Nothing is wiped: it is still that guild's, for the account's other characters.
    if not GuildOS:StillOnGuildDB() then return nil end
    local db = GuildOS.db
    local site = db and type(db.allianceLinkSite) == "table" and db.allianceLinkSite or nil
    local line, name, version
    if site and type(site.line) == "string" then
        line, name, version = site.line, site.name, site.version
    else
        line = db and db.allianceLink and db.allianceLink.line
        -- The alliance the site ended: not brought back by the copy it left in the note. A member told of the end by
        -- an officer's relay drops the note's copy of it too: the site's code goes in the note now (specs/156 §4).
        if line and line == db.allianceLinkSiteGone
           and (db.allianceLinkSiteGoneOwn or (db.allianceLink.note and db.allianceLink.by == Link.NOTE_BY)) then
            line = nil
        end
    end
    -- Compared field by field: every General and Trade line asks (through _Filter), and a string built
    -- here would be one more allocation per line (audit D2).
    if line ~= self._text or name ~= self._textName or version ~= self._textVersion then
        self._text, self._textName, self._textVersion = line, name, version
        self._config = line and Link.Parse(line) or nil
        if self._config and site then
            self._config.site, self._config.name, self._config.version = true, name, version
        end
    end
    return self._config
end

-- The guilds this client heard on the alliance `tag`'s channel: { [name] = lastSeen }.
function Link:Learned(tag)
    GuildOS.db.allianceLinkLearned = GuildOS.db.allianceLinkLearned or {}
    local all = GuildOS.db.allianceLinkLearned
    if tag and type(all[tag]) ~= "table" then
        all[tag] = {}
    end
    return tag and all[tag] or all
end

-- A guild heard on the channel holds the key: only who read it is there. Only
-- an open code keeps them: a listed one says its guilds itself.
function Link:Heard(guild)
    local cfg = self:Config()
    local mine = GuildOS.Alliance:MyGuildName()
    if not cfg or not cfg.open or type(guild) ~= "string" or guild == "" or guild == mine then
        return false
    end
    -- Whole or not at all: a name cut short would hash to another code and never name its lines again.
    if GuildOS:SanitizeUserText(guild, Link.NAME_MAX) ~= guild then
        return false
    end
    local learned = self:Learned(cfg.tag)
    local now = GetServerTime()
    local movers = self:Movers(cfg.tag)
    if movers[guild] then
        movers[guild] = nil   -- somebody of it the list does not name as a mover: heard as before
        self._learnRev = (self._learnRev or 0) + 1
    end
    local fresh = learned[guild] == nil
    if fresh or now - (tonumber(learned[guild]) or 0) > 3600 then
        learned[guild] = now
    end
    if fresh then
        self._learnRev = (self._learnRev or 0) + 1
        if GuildOS.AllianceChat then GuildOS.AllianceChat:_Notify() end
    end
    return fresh
end

-- The guild a three-character code stands for, or nil.
function Link:GuildOfCode(code)
    local cfg = self:Config()
    if not cfg then return nil end
    if cfg.codes[code] then return cfg.codes[code] end
    local mine = GuildOS.Alliance:MyGuildName()
    if mine and Link.Code(mine) == code then return mine end
    for name in pairs(self:Learned(cfg.tag)) do
        if Link.Code(name) == code then return name end
    end
    return nil
end

-- The site's guilds of the alliance in force (GOSALLY1 `guilds`, ours among them), when this client has read a block
-- of that very alliance (its tag and key version): (list, block), or nil with none, a pasted code, or no block read
-- yet (never read here: AllianceBlockIfRead). It may be days old, and a guild can join under the same key version,
-- so a guild missing from it is not refused for that: only its members, who it names, are checked (ListedGuildOf).
function Link:SiteList(cfg)
    cfg = cfg or self:Config()
    if not (cfg and cfg.site) then return nil end
    local I = GuildOS.CompanionImport
    local block = I and I.AllianceBlockIfRead and I:AllianceBlockIfRead()
    local a = type(block) == "table" and block.alliance
    if not a or a.tag ~= cfg.tag or (cfg.version and a.version ~= cfg.version) then return nil end
    if type(block.guilds) ~= "table" or #block.guilds == 0 then return nil end
    return block.guilds, block
end

-- Whether the site's list in hand names `guild`.
function Link:IsListed(guild)
    local list = self:SiteList()
    return list ~= nil and Link.Listed(list, guild) ~= nil
end

-- Pure. The entry of a site list that is `name` (SameGuildName), or nil.
function Link.Listed(list, name)
    if type(list) ~= "table" or type(name) ~= "string" then return nil end
    for _, g in ipairs(list) do
        if type(g) == "table" and GuildOS.SameGuildName(g.name, name) then return g end
    end
    return nil
end

-- The guild the site's list names a channel sender (`author`, as the channel gives it) a member of, or nil. Only a
-- positive identification counts (#471): the list may be days old and miss a guild that joined since under the same
-- key, so a sender it does not name is never refused for it. By the member's whole key ("Name-Realm", m.key): on
-- retail two namesakes of two realms are two people. WoW: Forever has no realms, and goes by the name.
local function noRealms()
    local c = GuildOS.Client
    return not (c and (c.isAnniversary or c.isRetail))
end
function Link:ListedGuildOf(block, author)
    if type(block) ~= "table" or type(author) ~= "string" then return nil end
    local byName = noRealms()
    if self._membersOf ~= block or self._membersByName ~= byName then
        local idx = {}
        for _, g in ipairs(block.guilds or {}) do
            for _, m in ipairs(type(g.members) == "table" and g.members or {}) do
                local k
                if type(m) == "table" then
                    if byName then
                        k = type(m.name) == "string" and shortName(m.name):lower() or nil
                    else
                        k = type(m.key) == "string" and m.key:lower() or nil
                    end
                end
                if k and k ~= "" then
                    if idx[k] == nil then idx[k] = g.name elseif idx[k] ~= g.name then idx[k] = false end
                end
            end
        end
        self._membersOf, self._membersByName, self._members = block, byName, idx
    end
    local k
    if byName then
        k = shortName(Link.Speaker(author)):lower()
    else
        k = GuildOS:SenderKey(author)
        k = k and k:lower()
    end
    return k and self._members[k] or nil
end

-- The guilds a member who changed guild was caught saying they are now (#471): { [tag] = { [guild] = seen } }. Never
-- an ally for that, until somebody of it the list does not name is heard (Heard clears it).
function Link:Movers(tag)
    GuildOS.db.allianceLinkMovers = type(GuildOS.db.allianceLinkMovers) == "table" and GuildOS.db.allianceLinkMovers or {}
    local all = GuildOS.db.allianceLinkMovers
    if type(all[tag]) ~= "table" then all[tag] = {} end
    local t, now, n = all[tag], GetServerTime(), 0
    for g, seen in pairs(t) do
        if now - (tonumber(seen) or 0) > Link.LEARN_TTL then t[g] = nil else n = n + 1 end
    end
    while n > 64 do
        local oldest, at
        for g, seen in pairs(t) do
            if not at or (tonumber(seen) or 0) < at then oldest, at = g, tonumber(seen) or 0 end
        end
        t[oldest] = nil
        n = n - 1
    end
    return t
end

-- The pact the rest of the alliance reads (Alliance:Get), or nil: only while
-- the guild holds a code, and a listed one names this guild.
function Link:Pact()
    local cfg = self:Config()
    local mine = GuildOS.Alliance:MyGuildName()
    if not cfg or not mine or (not cfg.open and not cfg.guilds[mine]) then
        return nil
    end
    local p = self._pact
    if not p or p.line ~= cfg.line or p.learnRev ~= (self._learnRev or 0) or p.mine ~= mine
       or p.name ~= (cfg.name or cfg.tag) or p.site ~= cfg.site or p.version ~= cfg.version then
        local guilds = { [mine] = { ambassadors = {}, joinedAt = 0 } }
        for _, name in ipairs(cfg.order) do
            guilds[name] = { ambassadors = {}, joinedAt = 0 }
        end
        -- A guild only a member who changed guild was heard naming is no ally (#471).
        local movers = self:Movers(cfg.tag)
        if cfg.open then
            local learned, now = self:Learned(cfg.tag), GetServerTime()
            for name, seen in pairs(learned) do
                if now - (tonumber(seen) or 0) > Link.LEARN_TTL then
                    learned[name] = nil
                elseif not (movers[name] and now - (tonumber(movers[name]) or 0) <= Link.LEARN_TTL) then
                    guilds[name] = { ambassadors = {}, joinedAt = 0 }
                end
            end
        end
        p = {
            source = "link", line = cfg.line, open = cfg.open, mine = mine,
            learnRev = self._learnRev or 0,
            tag = cfg.tag, name = cfg.name or cfg.tag, owner = cfg.order[1] or mine, revision = 0,
            guilds = guilds, key = cfg.key, site = cfg.site, version = cfg.version,
        }
        self._pact = p
    end
    -- A guild an officer blocked here: its lines are not shown on this account (Alliance:Block).
    GuildOS.db.allianceLinkBlocked = GuildOS.db.allianceLinkBlocked or {}
    p.blocked = GuildOS.db.allianceLinkBlocked
    return p
end

function Link:Active()
    return self:Pact() ~= nil
end

function Link:ChannelName()
    local cfg = self:Pact() and self:Config()
    if not cfg then return nil end
    if cfg._chan == nil then cfg._chan = Link.ChannelNameFor(cfg.tag, cfg.key) end
    return cfg._chan
end

function Link:ChannelIndex()
    local name = self:ChannelName()
    local id = name and GetChannelName and GetChannelName(name)
    return (id and id > 0) and id or nil
end

----------------------------------------------------------------------
-- Joining. Idempotent; AllianceChat's watchdog calls it.
----------------------------------------------------------------------
-- The channel this character joined, and with which key: { name, key }. Per character, since channel
-- membership is (the guild's db is shared by the account's characters).
local function me()
    return GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName() or "?", GetRealmName())
end
function Link:_Joined(set, value)
    GuildOS.db.allianceLinkJoined = GuildOS.db.allianceLinkJoined or {}
    local all = GuildOS.db.allianceLinkJoined
    if set then all[me()] = value end
    return all[me()]
end

-- Leaves the channel this character joined when it is not the one in force any more: the alliance ended, or
-- the key changed (a guild left, or the site reset it). True when it left one with the SAME name, which is
-- joined again with the new key on the next pass, once the server has let the old one go.
function Link:LeaveStale()
    if not GuildOS.db then return false end
    local j = self:_Joined()
    if type(j) ~= "table" or type(j.name) ~= "string" then return false end
    local name = self:ChannelName()
    local cfg = name and self:Config()
    if name and j.name:lower() == name:lower() and cfg and j.key == cfg.key then return false end
    -- The key turned and the old one is still listened on (specs/156 §4): the channel stays, as the one listened on.
    local prev = self:Prev()
    if prev and j.name:lower() == prev.name:lower() then
        self:_Joined(true, nil)
        Link.KeepListening("allianceLinkPrevJoined", prev, "alliance-prev")
        return false
    end
    self:_Joined(true, nil)
    GuildOS:NoteHiddenChannel(j.name, false)
    if GetChannelName and (GetChannelName(j.name) or 0) > 0 then
        GuildOS.Compat.LeaveChannel(j.name)
        return name ~= nil and j.name:lower() == name:lower()
    end
    return false
end

----------------------------------------------------------------------
-- The channel of the key before the last turn (guildos-web specs/156 §4): listened on, never spoken on, until the
-- site's `prev.until`. Who still holds the old code (a member whose client has not read the new one yet) speaks
-- there; who holds the new one hears them. A guild that left speaks there too until then, and nobody answers it.
----------------------------------------------------------------------
-- { name, password } of the channel listened on now, or nil: only with the site's code in force, its `prev` naming
-- another code, and `prev.until` still ahead.
function Link:Prev()
    local cfg = self:Config()
    if not (cfg and cfg.site) then return nil end
    local site = GuildOS.db and GuildOS.db.allianceLinkSite
    local p = type(site) == "table" and site.prev or nil
    if type(p) ~= "table" or p.line == cfg.line or (tonumber(p.till) or 0) <= GetServerTime() then return nil end
    if self._prevFor ~= p.line then
        local pc = Link.Parse(p.line)
        self._prevFor, self._prevChan = p.line, pc and { name = Link.ChannelNameFor(pc.tag, pc.key), password = pc.key }
    end
    return self._prevChan
end

-- Keeps this character in channel `want` ({ name, password }) only to listen, and out of the one recorded under
-- db[`field`] before (per character, as channels are) when it is another, or when `want` is nil. Joins go through
-- GuildOS:JoinChannelLate as `owner`, at most one every JOIN_GAP. True while it is in `want`. Shared with the
-- family's channel (Modules/Family.lua).
Link._listenAt = {}
function Link.KeepListening(field, want, owner)
    local db = GuildOS.db
    if not db then return false end
    db[field] = type(db[field]) == "table" and db[field] or {}
    local who = me()
    local rec = db[field][who]
    local Compat = GuildOS.Compat
    if type(rec) == "table" and type(rec.name) == "string" and not (want and rec.name:lower() == want.name:lower()) then
        db[field][who] = nil
        if GuildOS.CancelChannelJoin then GuildOS:CancelChannelJoin(rec.name, nil) end
        GuildOS:NoteHiddenChannel(rec.name, false)
        if Compat.ChannelId(rec.name) > 0 then Compat.LeaveChannel(rec.name) end
        rec = nil
    end
    if not want then return false end
    if Compat.ChannelId(want.name) == 0 then
        local t = (GetTime and GetTime()) or 0
        local last = Link._listenAt[field]
        if last and last.name == want.name and t - last.t < Link.JOIN_GAP then return false end
        Link._listenAt[field] = { name = want.name, t = t }
        local _, held = GuildOS:JoinChannelLate(want.name, want.password, { owner = owner })
        if held or Compat.ChannelId(want.name) == 0 then return false end
    end
    if not rec then db[field][who] = { name = want.name } end
    Compat.RemoveChannelFromFrames(want.name)
    GuildOS:NoteHiddenChannel(want.name, true)
    return true
end

-- The old key's channel joined while it is listened on, and left after.
function Link:EnsurePrev()
    if not GuildOS.db then return false end
    return Link.KeepListening("allianceLinkPrevJoined", self:Prev(), "alliance-prev")
end

-- Whether a channel's base name is the one listened on now.
function Link:IsPrevChannel(chanBaseName)
    local p = type(chanBaseName) == "string" and self:Prev()
    return p ~= nil and p ~= false and #chanBaseName == #p.name and chanBaseName:lower() == p.name:lower()
end

-- The character changed guild mid-session (#471): the db is still the old guild's, and so is its code. Nothing of it
-- is in force any more (Config), so the channel this character joined with it is left now, not at the next login.
-- The old guild's data stays where it is: it is that guild's, for the account's other characters in it.
function Link:_GuildChanged()
    if not GuildOS.db or GuildOS:StillOnGuildDB() then return false end
    self._pact, self._config, self._text, self._textName, self._textVersion = nil, nil, nil, nil, nil
    self._joinError, self._tries, self._triedAt, self._joinAt = nil, 0, nil, nil
    if GuildOS.CancelChannelJoin then GuildOS:CancelChannelJoin(nil, "alliance") end   -- one held for the old guild (#494)
    self:LeaveStale()
    Link.KeepListening("allianceLinkPrevJoined", nil)
    if GuildOS.AllianceChat then GuildOS.AllianceChat:_Notify() end
    return true
end

-- An alliance channel this character is in and holds no record of (#471): the game rejoins a character's channels
-- at login, and the record of the one it joined is in the db of the guild it joined it with, so a character that
-- changed guild came back to the old guild's channel with nothing here to leave it. Left once a login: every channel
-- of the code's shape ("GOSA" .. TAG .. six base-36 characters) that is not the one in force. An old pact's channel
-- of that shape is left too: nothing reads those any more (audit #448).
-- Pure. Whether `name` is exactly a code's channel: "GOSA", the tag (1 to 12 of A-Z and 0-9, a letter among them),
-- six base-36 characters of the key's hash (a-z, 0-9). A player's own channel ("GOSAlliance") is not.
function Link.IsChannelShape(name)
    if type(name) ~= "string" or #name < 4 + 1 + Link.CHANNEL_HASH_LEN or #name > 4 + 12 + Link.CHANNEL_HASH_LEN then
        return false
    end
    local tag = name:match("^GOSA([A-Z0-9]+)[a-z0-9][a-z0-9][a-z0-9][a-z0-9][a-z0-9][a-z0-9]$")
    return tag ~= nil and #tag <= 12 and tag:find("[A-Z]") ~= nil
end
function Link:LeaveForeign()
    if not GuildOS.db then return 0 end
    local prev = self:Prev()
    local left = GuildOS:LeaveForeignChannels("GOSA", function(n)
        return Link.IsChannelShape(n)
    end, { self:ChannelName(), prev and prev.name })
    local j = self:_Joined()
    if left > 0 and type(j) == "table" and type(j.name) == "string" and GetChannelName
       and (GetChannelName(j.name) or 0) == 0 then
        self:_Joined(true, nil)
    end
    return left
end

-- The hidden channel as 1.27 to 1.43 named it, "GOSA" .. TAG with no hash of the key, is the client's own
-- channel from then: left once per character when it is joined and is not the channel in force. The tags are the
-- codes this guild holds (the site's, the guild's own copy), the only ones whose old channel it can be in.
function Link:LeaveUnhashed()
    local db = GuildOS.db
    if not db or not GetChannelName then return false end
    db.allianceLinkUnhashedLeft = type(db.allianceLinkUnhashedLeft) == "table" and db.allianceLinkUnhashedLeft or {}
    local mine = db.allianceLinkUnhashedLeft[me()] or {}
    local current = (self:ChannelName() or ""):lower()
    local left = false
    for _, line in ipairs({ type(db.allianceLinkSite) == "table" and db.allianceLinkSite.line or false,
                            db.allianceLink and db.allianceLink.line or false }) do
        local cfg = line and Link.Parse(line)
        local old = cfg and ("GOSA" .. cfg.tag)
        if old and not mine[old] and old:lower() ~= current and (GetChannelName(old) or 0) > 0 then
            GuildOS.Compat.LeaveChannel(old)
            mine[old] = true
            db.allianceLinkUnhashedLeft[me()] = mine
            left = true
        end
    end
    return left
end

function Link:EnsureJoined()
    self:SyncSite()
    self:LeaveUnhashed()
    if self:LeaveStale() then
        return false
    end
    self:EnsurePrev()
    local name = self:ChannelName()
    if not name then
        return false
    end
    if not self:ChannelIndex() then
        -- A refusal (a wrong key, a ban, a bad name, too many channels) stands until the code, its key or the
        -- channel's name changes, or the player asks again (/gos ally join): joining again gets the same answer,
        -- and each try is one more line the server counts against the player.
        if self:Refused() then return false end
        -- At most one join every JOIN_GAP: the watchdog, the channel list's events and a login all come here.
        local now = (GetTime and GetTime()) or 0
        if self._joinFor == name and self._joinAt and now - self._joinAt < Link.JOIN_GAP then return false end
        self._joinFor, self._joinAt = name, now
        -- After the game's own channels (#494): one held is not a try, and the next pass finds it joined.
        local _, held = GuildOS:JoinChannelLate(name, self:Config().key, { owner = "alliance", own = true })
        if held then return false end
    end
    local ok = self:ChannelIndex() ~= nil
    self:_JoinTried(name, ok)
    if ok then
        self._joinAt = nil
        GuildOS.Compat.RemoveChannelFromFrames(name)
        local j = self:_Joined()
        if not (j and j.name == name and j.key == self:Config().key) then
            self:_Joined(true, { name = name, key = self:Config().key })
        end
        GuildOS:NoteHiddenChannel(name, true)
    end
    return ok
end

-- Why the channel could not be joined, for the screens and /gos ally status (#449): { name, reason, t } or nil.
-- `reason` is the server's notice (WRONG_PASSWORD, INVALID_NAME, BANNED, ...) or NO_ANSWER when JOIN_TRIES joins in
-- a row went unanswered. Cleared the moment the channel is joined, or when the code in force names another one.
Link.JOIN_TRIES = 3
Link.JOIN_GAP = 15   -- seconds between two counted tries
-- The notices that refuse the join itself: asking again gets the same answer, so nothing asks again on its own.
Link.JOIN_REFUSED = { WRONG_PASSWORD = true, BANNED = true, INVALID_NAME = true, TOO_MANY_CHANNELS = true }
function Link:JoinError()
    local e = self._joinError
    local cfg = e and self:Config()
    if e and (e.name ~= self:ChannelName() or (e.key and cfg and e.key ~= cfg.key)) then
        self._joinError, self._tries = nil, 0
        return nil
    end
    return e
end

-- The refusal in force for the channel of the code in force, or nil (then the watchdog may join).
function Link:Refused()
    local e = self:JoinError()
    return (e and Link.JOIN_REFUSED[e.reason]) and e or nil
end

-- /gos ally join: the player asks for the channel again, past a refusal and the wait between two joins.
function Link:Rejoin()
    self._joinError, self._tries, self._triedAt, self._joinAt = nil, 0, nil, nil
    self._refusalSaid = nil   -- a refusal of this new ask is said again, once
    if GuildOS.AllianceChat then GuildOS.AllianceChat:_Notify() end
end

function Link:_JoinTried(name, ok)
    if ok then
        if self._joinError then
            self._joinError = nil
            if GuildOS.AllianceChat then GuildOS.AllianceChat:_Notify() end
        end
        self._tries, self._triedAt = 0, nil
        return
    end
    -- Tries are counted JOIN_GAP apart: the watchdog, the channel list's events and a login all call this, and a
    -- burst of them before the server answers is one try, not three.
    if self._triesFor ~= name then self._tries, self._triedAt, self._triesFor = 0, nil, name end
    local now = (GetTime and GetTime()) or 0
    if self._triedAt and now - self._triedAt < Link.JOIN_GAP then return end
    self._triedAt = now
    self._tries = (self._tries or 0) + 1
    if self._tries >= Link.JOIN_TRIES and not (self._joinError and self._joinError.name == name) then
        self._joinError = { name = name, reason = "NO_ANSWER", t = GetServerTime() }
        if GuildOS.AllianceChat then GuildOS.AllianceChat:_Notify() end
    end
end

-- The server's notices about channels (CHAT_MSG_CHANNEL_NOTICE): ours are hidden from the chat frames (_Filter),
-- so a refusal is kept here, where the screens say it with its fix. `channel` is the event's base name, or its
-- "5. Name" string when the client gives no base name.
Link.NOTICE_OK = { YOU_JOINED = true, YOU_CHANGED = true, YOU_LEFT = true, SUSPENDED = true, THROTTLED = true }
function Link:_OnNotice(notice, channel)
    local name = self:ChannelName()
    if not name or type(notice) ~= "string" or type(channel) ~= "string" then return end
    local base = channel:match("^%d+%.%s*(.+)$") or channel
    if base:lower() ~= name:lower() then return end
    -- Anything but a join, a change or a leave refuses what we send: the timer sends wait (#466).
    if notice == "THROTTLED" or not Link.NOTICE_OK[notice] then GuildOS.Compat.HoldChannel(name) end
    if notice == "THROTTLED" then self:_MarkThrottled() end
    if Link.NOTICE_OK[notice] then
        if notice ~= "YOU_LEFT" and self._joinError then
            self._joinError = nil
            if GuildOS.AllianceChat then GuildOS.AllianceChat:_Notify() end
        end
        return
    end
    self:_Refuse(name, notice)
end

-- A refusal heard: kept for the screens and /gos ally status, said once in the chat frame (per channel and reason
-- a session), never again on each try.
function Link:_Refuse(name, reason)
    local cfg = self:Config()
    local was = self._joinError
    self._joinError = { name = name, reason = reason, t = GetServerTime(), key = cfg and cfg.key }
    self._refusalSaid = self._refusalSaid or {}
    local said = name:lower() .. "\t" .. tostring(reason)
    if Link.JOIN_REFUSED[reason] and not self._refusalSaid[said] then
        self._refusalSaid[said] = true
        GuildOS:Print("|cffFF9900" .. tostring(Link.JoinErrorText(self._joinError)) .. "|r "
            .. L["Type /gos ally join to try again."])
    end
    if not (was and was.name == name and was.reason == reason) and GuildOS.AllianceChat then
        GuildOS.AllianceChat:_Notify()
    end
end

-- "You have joined too many channels" comes as a system line, not a channel notice: it refuses the join in progress.
function Link:_OnSystem(msg)
    -- "Too fast" answering one of our timer sends (the map's, the family's): that channel's timer sends wait.
    local own, ours = GuildOS.Compat.OwnChannelThrottle(msg), self:ChannelName()
    if own and ours and own:lower() == ours:lower() then GuildOS.Compat.HoldChannel(own) end
    if type(_G.ERR_CHAT_THROTTLED) == "string" and msg == _G.ERR_CHAT_THROTTLED then
        if self:ChannelIndex() then self:_MarkThrottled() end
        return
    end
    local text = _G.ERR_TOO_MANY_CHAT_CHANNELS
    if type(text) ~= "string" or msg ~= text then return end
    local name = self:ChannelName()
    if name and not self:ChannelIndex() and self._joinFor == name then self:_Refuse(name, "TOO_MANY_CHANNELS") end
end

-- Why the channel check has not measured yet, or measured them off: one localized phrase (Compat.ChannelAddonState,
-- Probe:AutoChannelWhy).
local function checkReason(why)
    if why == "refused" then return L["the game refused the test message"]
    elseif why == "silent" then return L["the test message did not come back"]
    elseif why == "combat" then return L["in combat or an encounter"]
    elseif why == "lockdown" then return L["the game is holding chat"]
    elseif why == "channels" then return L["too many channels joined"]
    elseif why == "nojoin" then return L["the test channel could not be joined"]
    elseif why == "nonumber" then return L["the test channel had no number yet"]
    end
    return L["waiting for the game's channels"]   -- "wait", "busy"
end

-- Where the hidden channels' background messages (the allies' map, the family's hello and invite requests) stand,
-- one localized line: on, off and why, or pending while the automatic check (Probe:AutoChannel) has not measured on
-- this game build. Never asks the player to type anything: the check runs by itself (#535).
function Link.ChannelCheckText()
    local state, why = GuildOS.Compat.ChannelAddonState()
    if state == "on" then return L["Hidden channel check: on. Background messages on the hidden channels go."] end
    if state == "off" then
        return string.format(L["Hidden channel check: off (%s). Background messages on the hidden channels (the allies' map, the family's hello and invite requests) stay off; this client still hears the others."],
            checkReason(why))
    end
    local P = rawget(GuildOS, "Probe")
    local wait, final
    if P and P.AutoChannelWhy then wait, final = P:AutoChannelWhy() end
    if not wait then return L["Hidden channel check: pending. It runs by itself a moment after login."] end
    return string.format(final and L["Hidden channel check: pending (%s). It tries again at the next login."]
        or L["Hidden channel check: pending (%s). It tries again in a minute."], checkReason(wait))
end

-- Link.ChannelCheckText where the channel's background messages do not go now, nil where they do (#466).
function Link.ChannelOffNote()
    if GuildOS.Compat.ChannelAddonOK() then return nil end
    return Link.ChannelCheckText()
end

-- What a join error means to the player, and what fixes it: one localized line.
function Link.JoinErrorText(e)
    if not e then return nil end
    if e.reason == "WRONG_PASSWORD" then
        return L["The alliance channel refused the key: the guilds do not hold the same code. Every guild needs the same one, from guildos.me or pasted by an officer."]
    elseif e.reason == "INVALID_NAME" then
        return L["The server refused the alliance channel's name. Use a shorter tag, letters and digits only, and save the code again."]
    elseif e.reason == "BANNED" then
        return L["This character was banned from the alliance channel."]
    elseif e.reason == "TOO_MANY_CHANNELS" then
        return L["The alliance channel could not be joined: this character is in too many channels. Leave one and type /gos ally join."]
    end
    return L["The alliance channel did not answer. Try /reload; if it stays, send /gos ally status to the maintainer."]
end

----------------------------------------------------------------------
-- Out: only ever inside the player's key press
----------------------------------------------------------------------
Link.THROTTLE_HOLD = 5   -- seconds after the server's "throttled" notice in which a line goes in one part

-- Channel lines one key press may carry (Link.Split's parts): MAX_PARTS, or one where /gos debug probe invite heard
-- the second channel line of a key press refused (Compat.ProbedHardware("channelTwice")).
function Link.PartsPerPress()
    local probed = GuildOS.Compat.ProbedHardware and GuildOS.Compat.ProbedHardware("channelTwice")
    if probed and probed.click == false then return 1 end
    -- Measured by the echo (audit C6): a second part lost after its first came back, on either channel.
    if Link:OnePerPress() then return 1 end
    local F = GuildOS.Family
    if F and F.OnePerPress and F:OnePerPress() then return 1 end
    return Link.MAX_PARTS
end

-- Whether the server said "throttled" (the channel notice, or the chat error) less than THROTTLE_HOLD ago.
function Link:Throttled()
    local now = (GetTime and GetTime()) or 0
    return self._throttledAt ~= nil and now - self._throttledAt < Link.THROTTLE_HOLD
end

function Link:_MarkThrottled()
    self._throttledAt = (GetTime and GetTime()) or 0
    self.stats.throttled = (self.stats.throttled or 0) + 1
    -- The part sent last and not echoed is the one the server dropped.
    local P, t = Link.pending, self._throttledAt
    for k = #P, 1, -1 do
        if t - P[k].t <= 2 then
            table.remove(P, k)
            self.stats.echo.throttled = self.stats.echo.throttled + 1
            break
        end
    end
end

----------------------------------------------------------------------
-- The delivery echo (audit C5, as the family's since #588): each part this client says on the alliance's channel
-- comes back to it from the server when the server took it. One that does not within ECHO_WAIT seconds reads lost.
-- A second part lost after its first came back means this client's key press carries one channel line: from then
-- on, one (OnePerPress, also for the family's channel: Link.PartsPerPress).
----------------------------------------------------------------------
Link.ECHO_WAIT = 6
Link.ECHO_MAX  = 40
Link.pending = {}   -- parts sent and not echoed yet: { text, i, send, t }
Link.stats.echo = { sent = 0, confirmed = 0, lost = 0, throttled = 0 }

function Link:OnePerPress()
    local db = GuildOS.db
    return db and type(db.alliancePrefs) == "table" and db.alliancePrefs.onePerPress == true or false
end

function Link:_SetOnePerPress(on)
    local db = GuildOS.db
    if not db then return end
    db.alliancePrefs = type(db.alliancePrefs) == "table" and db.alliancePrefs or {}
    db.alliancePrefs.onePerPress = on and true or nil
end

function Link:_Await(part, i, send)
    local P = Link.pending
    if #P >= Link.ECHO_MAX then table.remove(P, 1) end
    P[#P + 1] = { text = part, i = i, send = send, t = (GetTime and GetTime()) or 0 }
    self.stats.echo.sent = self.stats.echo.sent + 1
    GuildOS.Compat.After(Link.ECHO_WAIT + 0.5, function() GuildOS:SafeCall(Link._Expire, Link) end)
end

-- Our own line came back from the channel: the part it is reached the others.
function Link:_Echo(msg)
    local P = Link.pending
    for k = 1, #P do
        if P[k].text == msg then
            local e = table.remove(P, k)
            self.stats.echo.confirmed = self.stats.echo.confirmed + 1
            self._echoed = self._echoed or {}
            self._echoed[e.send] = math.max(self._echoed[e.send] or 0, e.i)
            return true
        end
    end
    return false
end

function Link:_Expire(at)
    local P, t = Link.pending, at or ((GetTime and GetTime()) or 0)
    local k = 1
    while k <= #P do
        local e = P[k]
        if t - e.t >= Link.ECHO_WAIT then
            table.remove(P, k)
            self.stats.echo.lost = self.stats.echo.lost + 1
            if e.i >= 2 and self._echoed and (self._echoed[e.send] or 0) >= 1 and not self:OnePerPress() then
                self:_SetOnePerPress(true)
                GuildOS:Print("|cffFF9900" .. L["The second part of a long /g did not reach the alliance: from now on each /g goes to the alliance in one line."] .. "|r")
            end
        else
            k = k + 1
        end
    end
end

-- "x of y lines confirmed", for the screens and /gos ally status; nil before anything was sent this session.
function Link:EchoText()
    local e = self.stats.echo
    if e.sent == 0 then return nil end
    return string.format(L["%d of %d lines confirmed by the channel this session"], e.confirmed, e.sent)
        .. (e.lost > 0 and (" · " .. string.format(L["%d lost"], e.lost)) or "")
end

-- `budget` ({ left }), from OnPlayerChat: the channel lines this key press may still carry, shared with the family's
-- channel (Modules/Family.lua), which takes its turn first; nil, a press of its own (the room's button).
function Link:Say(kind, text, budget)
    -- The leader's switches (site spec 123): this guild says its /g only when it sends the chat, the room's lines
    -- only when it sends the room.
    if not self:Shares(kind == "A" and "room" or "chat", "send") then
        self.stats.withheld = (self.stats.withheld or 0) + 1
        return false
    end
    local pact = self:Pact()
    local index = self:ChannelIndex()
    local mine = GuildOS.Alliance:MyGuildName()
    if not pact or not index or not mine then
        return false
    end
    local ok = false
    -- What one key press may carry: the parts of the line, one where the probe heard a second channel line from the
    -- same key press refused, and one while the server's "throttled" notice is fresh (the rest would be dropped,
    -- and each counts against the player).
    local most = budget and budget.left or Link.PartsPerPress()
    if self:Throttled() then most = math.min(most, 1) end
    self._sendN = (self._sendN or 0) + 1
    local send = self._sendN
    local used = 0
    for i, part in ipairs(Link.Split(kind, Link.Code(mine), text, mine)) do
        if budget then budget.left = math.max(0, budget.left - (i <= most and 1 or 0)) end
        if i > most then
            self.stats.unsent = (self.stats.unsent or 0) + 1
            self:_Later(kind, part)
        elseif GuildOS.Compat.SendChannelMessage(part, index) then
            used = used + 1
            ok = true
            self.stats.sent = self.stats.sent + 1
            self:_Await(part, i, send)
        else
            -- A chat lockdown (combat on WoW: Forever) or a client that refused it: the game's own /g still went.
            used = used + 1
            self.stats.unsent = (self.stats.unsent or 0) + 1
            self:_Later(kind, part)
        end
    end
    -- What this press may still carry takes what an earlier press could not (WoW: Forever, audit C1).
    if ok and kind == "G" then
        local spare = budget and budget.left or (most - used)
        while spare > 0 and #Link.later > 0 do
            local e = table.remove(Link.later, 1)
            if (GetTime and GetTime() or 0) - e.t <= Link.LATER_TTL then
                if GuildOS.Compat.SendChannelMessage(e.part, index) then
                    self.stats.sent = self.stats.sent + 1
                    self.stats.late = (self.stats.late or 0) + 1
                    self:_Await(e.part, 1, send)
                end
                spare = spare - 1
                if budget then budget.left = math.max(0, budget.left - 1) end
            end
        end
    end
    return ok
end

-- A part of the player's own /g that did not go, kept for the next press where nobody else carries it: only where
-- the channel takes no addon message (WoW: Forever; elsewhere a guildmate's client carries it, ChatRelay). At most
-- LATER_MAX, each for LATER_TTL seconds.
Link.later = {}
Link.LATER_MAX, Link.LATER_TTL = 3, 120
function Link:_Later(kind, part)
    if kind ~= "G" or GuildOS.Compat.ChannelAddonOK() then return end
    if #Link.later >= Link.LATER_MAX then table.remove(Link.later, 1) end
    Link.later[#Link.later + 1] = { part = part, t = (GetTime and GetTime()) or 0 }
end

-- A line of /g the player just sent. Officer chat and the guild's other
-- channels never come here.
-- Whether this client's key press carries one channel line only (/gos debug probe invite heard the second refused):
-- then the family's channel and the alliance's share it.
function Link.SharedPress()
    return Link.PartsPerPress() == 1
end

-- Which channel speaks first on this key press (audit C6): "ally" or "fam". With no family, or no alliance, only the
-- one there is. A family seated whole in the alliance (every other guild of it among the alliance's guilds, the
-- block of guildos-web specs/156 §3) hears the alliance's channel too: the alliance goes first, and its one line
-- reaches every guild. Otherwise the two take turns from one press to the next, so neither is always the second
-- line of a press, which is the one a server that takes one line a press refuses.
function Link:PressOrder()
    local F = GuildOS.Family
    local fam = F and F.Active and F:Active()
    if not fam then return "ally" end
    if not self:Active() then return "fam" end
    if self:CoversFamily() and self:Shares("chat", "send") then return "ally", true end
    Link._pressTurn = not Link._pressTurn
    return Link._pressTurn and "fam" or "ally"
end

-- Whether every other guild of this guild's family is one of the alliance's guilds, as the site's block names them.
function Link:CoversFamily()
    local F = GuildOS.Family
    local fam = F and F.Get and F:Get()
    local cfg = self:Config()
    local site = cfg and cfg.site and GuildOS.db and GuildOS.db.allianceLinkSite
    local list = type(site) == "table" and site.guilds or nil
    if not (fam and type(list) == "table") then return false end
    for _, g in ipairs(fam.guilds) do
        local seated = false
        for _, a in ipairs(list) do
            if GuildOS.SameGuildName(a.name, g.name) then seated = true break end
        end
        if not seated then return false end
    end
    return true
end

function Link:OnPlayerChat(chatType, text)
    if chatType ~= "GUILD" then return end
    local F = GuildOS.Family
    local fam = F and F.OnPlayerChat and F
    local first = self:PressOrder()
    -- One line a press where the server refuses the next (a refused line is a lost one): both channels share it.
    -- Else each channel its own lines of the press (review of c72e0dc: a shared budget starved the alliance).
    local budget = Link.SharedPress() and { left = 1 } or nil
    local function ally() self:Say("G", text, budget) end
    local function family() if fam then GuildOS:SafeCall(F.OnPlayerChat, F, chatType, text, budget) end end
    if first == "fam" then family() ally() else ally() family() end
end

----------------------------------------------------------------------
-- In
----------------------------------------------------------------------
-- The guild a channel line came from, or nil. `author` is the channel's
-- sender, which nobody can forge, and only who read the key is on the channel:
-- that is the whole trust, as in GreenWall. No ambassador, no roster check: a
-- synced roster can be days old (somebody changed guild, a namesake on another
-- realm, the index is by short name) and a stale one used to drop real lines in
-- silence (issue #431). Our own guild's code counts only in the room: its /g we
-- already hear from the game itself. `quiet`: name the guild but record nothing of it (Heard): a line of a kind
-- this guild does not receive is not shown, so it does not make its speaker "on now" either (review #449).
function Link:GuildOfLine(code, author, kind, said, quiet)
    local pact = self:Pact()
    if not pact then
        return nil
    end
    -- The site's list, when this client has read it (#471), names the allied guilds' members: one of them speaking
    -- for another guild than theirs changed guild and kept the key. Their line is dropped and learns nothing.
    local _, listBlock = self:SiteList()
    local A = GuildOS.Alliance
    local mine = A:MyGuildName()
    local guild
    -- 1. The listed code names its guilds itself.
    local cfg = self:Config()
    if cfg and cfg.codes[code] then guild = cfg.codes[code] end
    -- 2. The line names its own guild (protocol 2, #449), believed when the name is the code's.
    said = Link.WireName(said)
    if not guild and said and Link.Code(said) == code then
        guild = (mine and GuildOS.SameGuildName(said, mine)) and mine or said
    end
    -- 3. Ours, then the guilds heard before.
    if not guild then guild = self:GuildOfCode(code) end
    -- 4. The alliance's directory from guildos.me names the guilds and their members (GOSALLY1): a guild whose code
    -- the line carries, or the speaker's own guild there, before the generic "Allied guild" (#449).
    if not guild then
        local dir = A.Directory and A:Directory() or {}
        for _, g in ipairs(dir) do
            if type(g) == "table" and type(g.guild) == "string" and Link.Code(g.guild) == code then
                guild = g.guild
                break
            end
        end
        if not guild and A._DirectoryRow then
            local _, dg = A:_DirectoryRow(Link.Speaker(author))
            if type(dg) == "string" and Link.Code(dg) == code then guild = dg end
        end
    end
    local of = listBlock and self:ListedGuildOf(listBlock, author)
    -- An old line names no guild: the list's own guild for the speaker stands when its code is the line's.
    if not guild and of and Link.Code(of) == code then guild = of end
    if of and not (guild and guild ~= L["Allied guild"] and GuildOS.SameGuildName(of, guild))
       and guild and guild ~= L["Allied guild"] and self:IsListed(guild) then
        -- A member who changed between two guilds of the alliance, before the site's list caught up (audit C7):
        -- their line shows under the guild it names, which is one of ours. Counted, never dropped.
        self.stats.moved = (self.stats.moved or 0) + 1
        of = nil
    end
    if of and not (guild and guild ~= L["Allied guild"] and GuildOS.SameGuildName(of, guild)) then
        if guild and guild ~= L["Allied guild"] and not quiet and not self:IsListed(guild) then
            local movers = self:Movers(pact.tag)
            local fresh = movers[guild] == nil
            movers[guild] = GetServerTime()
            if fresh then self._learnRev = (self._learnRev or 0) + 1 end
        end
        self.stats.movers = (self.stats.movers or 0) + 1
        return nil
    end
    if not guild and pact.open then
        guild = L["Allied guild"]   -- a guild we have not met: shown all the same, never dropped
    end
    if not guild or A:IsBlocked(guild) then
        return nil
    end
    if guild == mine and kind ~= "A" then
        return nil
    end
    if guild ~= L["Allied guild"] and not quiet then
        self:Heard(guild)   -- the line came through the key: it holds it
        A:Heard(Link.Speaker(author), guild)   -- and its speaker is on now
    end
    return guild
end

-- Whether a channel sender is this character: by the name this client gives them (Speaker), so WoW: Forever's
-- "First-Surname" is the player's "First Surname", and a namesake on another realm is not the player.
function Link.IsMe(author)
    local player = GuildOS.Compat.PlayerName() or ""
    return Link.Speaker(author):lower() == player:lower()
end

-- The last line heard from each guild this session, for /gos ally status: { [guild] = { t, who, kind, proto } }.
Link.last = {}

-- The class a GUID names, or nil: none given, or one this client has not learnt yet.
local function classOfGuid(guid)
    if not guid or not GetPlayerInfoByGUID or GuildOS.Compat.IsSecret(guid) then return nil end
    local _, c = GetPlayerInfoByGUID(guid)
    if type(c) == "string" and c ~= "" and not GuildOS.Compat.IsSecret(c) then return c end
    return nil
end

-- The class of `who` (as Speaker names them) of `guild`, for the colour of their name (#708). The line's GUID says it,
-- but a line a guildmate carried (ChatRelay) has none, and the game does not know every GUID yet: then what an
-- earlier line of theirs said, or the guildmate who carried it (Link.LearnClass), then the site's directory, when it
-- has them in the same guild. A family has no directory (#726), so what was learnt is kept across sessions.
Link.ClassOfGuid = classOfGuid
Link.CLASS_MAX  = 1000   -- names kept (db.alliedClasses); past it the list starts over
Link.GUID_RETRY = 2      -- seconds before a GUID the game did not know is asked again, for their next line
Link.noClass = { noGuid = 0, unknown = 0 }   -- names drawn without a class this session, and why (/gos family status)
Link._asking = {}
Link.CLASS_HOLD = 1      -- seconds a character's first line waits for the class the game was just asked (#770)
Link._held = {}          -- [speaker] = { draw, ... }: their lines waiting, in order
Link._waited = {}        -- [speaker] = true: waited for once this session, never again

local function classStore()
    local db = GuildOS.db
    if not db then return nil end
    if type(db.alliedClasses) ~= "table" then db.alliedClasses = {} end
    return db.alliedClasses
end

-- `class` learnt for `who`. `said`: another client's word (ChatRelay), which never replaces what is known.
function Link.LearnClass(who, class, said)
    local store = classStore()
    local key = tostring(who or ""):lower()
    if not store or key == "" or type(class) ~= "string" then return end
    if not (GuildOS.ClassColors and GuildOS.ClassColors[class]) then return end
    if store[key] == class or (said and store[key]) then return end
    if not store[key] then
        local n = 0
        for _ in pairs(store) do n = n + 1 end
        if n >= Link.CLASS_MAX then store = {}; GuildOS.db.alliedClasses = store end
    end
    store[key] = class
end

-- Learns the class a GUID names, for a line of `who` that is not drawn or before they say one; asked again in
-- GUID_RETRY when the game does not know it yet. The class, or nil, and whether there is a GUID to wait for.
function Link.AskClass(who, guid)
    local key = tostring(who or ""):lower()
    local class = classOfGuid(guid)
    if class then
        Link.LearnClass(who, class)
        return class
    end
    local hasGuid = not GuildOS.Compat.IsSecret(guid) and type(guid) == "string" and guid ~= ""
    if hasGuid and not Link._asking[key] then
        Link._asking[key] = true
        GuildOS.Compat.After(Link.GUID_RETRY, function()
            Link._asking[key] = nil
            Link.LearnClass(who, classOfGuid(guid))
        end)
    end
    return nil, hasGuid
end

-- What is known of the class now, and whether there is a GUID the game may still answer.
local function knownClass(who, guild, guid)
    local class, hasGuid = Link.AskClass(who, guid)
    if class then return class end
    local store = classStore()
    local key = tostring(who or ""):lower()
    if store and store[key] then return store[key] end
    local A = GuildOS.Alliance
    local row, of
    if A and A._DirectoryRow then row, of = A:_DirectoryRow(who) end
    if row and type(row.class) == "string" and type(guild) == "string" and GuildOS.SameGuildName(of, guild) then
        return row.class
    end
    return nil, hasGuid
end

function Link.ClassOf(who, guild, guid)
    local class, hasGuid = knownClass(who, guild, guid)
    if class then return class end
    local why = hasGuid and "unknown" or "noGuid"
    Link.noClass[why] = Link.noClass[why] + 1
    return nil
end

-- `draw(class)` for a line of `who`: at once, or after CLASS_HOLD when nobody knows the class and the game was only
-- now asked for their GUID (#770). Once per character a session; what they say meanwhile waits behind it.
function Link.WithClass(who, guild, guid, draw)
    local key = tostring(who or ""):lower()
    local held = Link._held[key]
    if held then
        held[#held + 1] = draw
        return
    end
    local class, hasGuid = knownClass(who, guild, guid)
    if class or not hasGuid or Link._waited[key] then
        draw(class or Link.ClassOf(who, guild, guid))
        return
    end
    Link._waited[key] = true
    held = { draw }
    Link._held[key] = held
    GuildOS.Compat.After(Link.CLASS_HOLD, function()
        Link._held[key] = nil
        for _, one in ipairs(held) do
            GuildOS:SafeCall(function() one(Link.ClassOf(who, guild, guid)) end)
        end
    end)
end

-- For /gos ally status and /gos family status: the names drawn in the chat's own colour, and why.
function Link.ClassText()
    return string.format("names without a class colour: %d carried without a GUID · %d the game did not know yet",
        Link.noClass.noGuid, Link.noClass.unknown)
end

-- `relayed`: a guildmate of the speaker carried the line (Modules/ChatRelay.lua), already counted there.
function Link:_OnChannel(msg, author, lang, _, target, flags, _, _, chanBaseName,
                         _, lineID, guid, relayed)
    if not self:_Filter(chanBaseName) then
        return
    end
    if GuildOS.Compat.IsSecret(msg, author) or not msg or not author then
        return
    end
    if Link.IsMe(author) then
        self:_Echo(msg)   -- our own line back from the channel: it reached the others
        return
    end
    self.stats.heard = self.stats.heard + 1
    local kind, code, text, said, proto = Link.Decode(msg)
    -- Carried by its speaker: no guildmate of theirs carries it again (ChatRelay), and a relay of it already drawn
    -- is not drawn twice.
    local R = GuildOS.ChatRelay
    if kind == "G" and R and not relayed and not R:Arrived("ally", Link.Speaker(author), text, "author") then
        self.stats.twice = (self.stats.twice or 0) + 1
        Link.AskClass(Link.Speaker(author), guid)   -- the relay had no GUID: this copy names the class (#770)
        return
    end
    -- The leader's switches (site spec 123), read first: a kind this guild does not receive names its guild for the
    -- counts below and nothing more (no presence from it).
    local recv = kind ~= nil and self:Shares(kind == "A" and "room" or "chat", "recv")
    local guild = kind and self:GuildOfLine(code, author, kind, said, not recv)
    if not guild then
        self.stats.dropped = self.stats.dropped + 1
        return
    end
    local who = Link.Speaker(author)
    Link.last[guild] = { t = GetServerTime(), who = who, kind = kind, proto = proto }
    if GuildOS.Compat.IsIgnored(author) then
        return
    end
    -- What this guild does not receive is not shown, before the player's own hide and block (which stay).
    if not recv then
        self.stats.withheld = (self.stats.withheld or 0) + 1
        return
    end
    local chat = GuildOS.AllianceChat
    -- The stored text is the clean one (HideMessage): the line is cleaned the same way before it is looked up (C8).
    if chat and chat:HiddenSet()[chat.HiddenKey(who, GuildOS:SanitizeChatLine(text, 255))] then
        return
    end
    if kind == "A" then
        if chat then chat:PushLine(who, guild, text) end
        return
    end
    -- Which chat the line is (#618): a guild of our family's is the family's chat, heard here because the family sits
    -- in the alliance too; any other the alliance's. Each shows where the player sends it, or nowhere.
    local F0 = GuildOS.Family
    local which = (F0 and F0:IsOtherGuild(guild)) and "family" or "alliance"
    if chat and chat:Route(which) == "off" then
        self.stats.withheld = (self.stats.withheld or 0) + 1
        return
    end
    -- A guild of our family (site spec 127) is heard on the family's channel too: the same speaker's same line drawn
    -- from there a moment ago is not drawn again (Family.Seen), and nothing is left out only for its guild.
    local F = GuildOS.Family
    if F and F:IsOtherGuild(guild) and F.Seen("ally", who, text, (GetTime and GetTime()) or 0) then
        self.stats.family = (self.stats.family or 0) + 1
        return
    end
    self.stats.shown = self.stats.shown + 1
    -- The speaker's class: the plain line names them in their class colour as /g does (#449: on WoW: Forever the
    -- game's handler never takes the replay, so every allied name came out in plain green).
    Link.WithClass(who, guild, guid, function(class)
        Link.DrawGuildLine(guild, author, text, class, lang, target, flags, lineID, guid, which)
        if GuildOS.GuildChat and GuildOS.GuildChat.AddAllied then
            GuildOS.GuildChat:AddAllied(guild, { n = who, m = text, c = class })
        end
    end)
end

-- Somebody joined or left the hidden channel (CHAT_MSG_CHANNEL_JOIN / _LEAVE): only who holds the key is there, so
-- a member of an allied guild the directory names is on now before they say a word, and one who left is not (#449).
function Link:_OnPresence(event, author, chanBaseName, guid)
    if not self:_Filter(chanBaseName) or type(author) ~= "string" or author == "" or Link.IsMe(author) then return end
    local A = GuildOS.Alliance
    local who = Link.Speaker(author)
    if event == "CHAT_MSG_CHANNEL_LEAVE" then
        A:Gone(who)
    else
        Link.AskClass(who, guid)
        if GuildOS.ChatRelay then GuildOS.ChatRelay:Joined("ally") end
        local _, guild = A:_DirectoryRow(who)
        if type(guild) ~= "string" or A:IsBlocked(guild) then return end
        A:Heard(who, guild)
    end
    if GuildOS.AllianceChat then GuildOS.AllianceChat:_Notify() end
end

----------------------------------------------------------------------
-- Where an allied /g line is drawn (#540).
--
-- The default chat: through each chat frame that shows /g, as the game draws CHAT_MSG_GUILD (Compat.ReplayChatEvent),
-- the plain line (FormatPlain) where the frame's handler will not take it. A chat addon that draws its own window
-- reads the game's frames its own way, and the replay is not one it shows:
--   * Chattynator runs the game's chat events on its own frame, and of the game's frames takes only what an addon
--     prints with DEFAULT_CHAT_FRAME:AddMessage, skipping anything said from inside a chat frame's event handler
--     (a replay through ChatFrame1's OnEvent is). Its window never shows the other frames.
--   * Ellesmere Chat (EllesmereUI) copies every OPEN chat frame's AddMessage into its windows: a frame the game
--     has not opened has no window there.
-- With one of them loaded the line goes in plain: for Ellesmere by AddMessage to the open frames that show /g (the
-- default frame when none does). The player can name the chat window instead (AllianceChat prefs.chatFrame,
-- /gos ally gframe): only that one is drawn in.
--   * Chattynator has windows and tabs of its own, and a line printed on the default frame shows in every tab that
--     takes addon lines (gmtron: only the first window, whatever was picked). Its API adds a line to one tab
--     (Chattynator.API.AddMessageToWindowAndTab), and its saved settings (CHATTYNATOR_CONFIG, read only) say
--     what each tab shows: the line goes to the tabs that show guild chat, in the window picked (a number is
--     Chattynator's window) or in every window. A tab only takes the lines of an addon its filter lets in, so a
--     tab of guild chat alone (Chattynator's own Guild tab) refuses ours until the player ticks GuildOS in its
--     filter: then the line goes to a tab of that window that takes it, and the setting says so (ChattyWarning).
----------------------------------------------------------------------
Link.CHAT_UIS = {
    { addon = "Chattynator", name = "Chattynator", only = "default" },
    { addon = "EllesmereUIChat", name = "Ellesmere Chat", only = "open" },
}

-- The chat addon loaded that draws its own window (an entry of CHAT_UIS), or nil for the game's chat.
function Link.ChatUI()
    for _, ui in ipairs(Link.CHAT_UIS) do
        if GuildOS.Compat.IsAddOnLoaded(ui.addon) then return ui end
    end
    return nil
end

-- The chat window the player sent `which` chat to ("alliance" by default, or "family"; AllianceChat:Route, #618),
-- 1..NUM_CHAT_WINDOWS, or nil for every window that shows /g.
function Link.PickedChatFrame(which)
    local chat = GuildOS.AllianceChat
    local route = chat and chat.Route and GuildOS.db and chat:Route(which or "alliance")
    return type(route) == "number" and route or nil
end

local function frameOpen(i)
    if i == 1 or type(FCF_IsChatWindowIndexActive) ~= "function" then return true end
    local ok, yes = pcall(FCF_IsChatWindowIndexActive, i)
    return not ok or (yes and true or false)
end

local function drawIn(f, plain, guild, author, text, class, lang, target, flags, lineID, guid, which)
    if not f then return false end
    -- The game's handler colours a name by its GUID alone: with a class it cannot find there, on a client that colours
    -- /g by class, the line is ours to write (#708), with the clock the player's chat shows.
    local stamp = ""
    if not plain and class and f.AddMessage and not classOfGuid(guid) and GuildOS.Compat.GuildChatByClass() then
        plain, stamp = true, GuildOS.Compat.ChatTimestamp()
    end
    if not plain then
        local tagged = Link.TagText(guild, which) .. text
        if GuildOS.Compat.ReplayChatEvent(f, "CHAT_MSG_GUILD", tagged, author, lang, "", target, flags,
                                          0, 0, "", 0, lineID, guid) then
            return true
        end
    end
    if not f.AddMessage then return false end
    -- In the guild chat's own colour: AddMessage without one prints white (#449, the allied lines showed white
    -- under green guild lines where the game's handler would not take the replay).
    local r, g, b = Link.GuildChatColor()
    return (pcall(f.AddMessage, f, stamp .. Link.FormatPlain(guild, author, text, class, which), r, g, b))
end

----------------------------------------------------------------------
-- Chattynator's windows and tabs (Chattynator/API/Main.lua, Display/Tabs.lua GetFilter).
----------------------------------------------------------------------
-- The source Chattynator files our lines under: the folder of the file that calls its API.
Link.ADDON_FOLDER = ADDON_FOLDER or "GuildOS"

-- Its windows, each a list of tabs ({ name, groups, addons, invert }), from the profile in use; nil unreadable.
function Link.ChattyWindows()
    local cfg = _G.CHATTYNATOR_CONFIG
    if type(cfg) ~= "table" then return nil end
    local profiles = type(cfg.Profiles) == "table" and cfg.Profiles or nil
    local prof = profiles and (profiles[_G.CHATTYNATOR_CURRENT_PROFILE or "DEFAULT"] or profiles.DEFAULT) or cfg
    local windows = type(prof) == "table" and prof.windows
    if type(windows) ~= "table" or #windows == 0 then return nil end
    return windows
end

-- A tab shows guild chat: listed, or not left out of one that shows everything but what it names (invert).
function Link.ChattyShowsGuild(tab)
    local groups = type(tab) == "table" and type(tab.groups) == "table" and tab.groups or {}
    if type(tab) ~= "table" then return false end
    if tab.invert then return groups.GUILD ~= false end
    return groups.GUILD == true
end

-- A tab takes a line an addon adds to it: all addons' lines, or ours by name (Chattynator's ADDON filter).
function Link.ChattyTakesOurs(tab)
    if type(tab) ~= "table" then return false end
    local groups = type(tab.groups) == "table" and tab.groups or {}
    local addons = type(tab.addons) == "table" and tab.addons or {}
    if tab.invert then return groups.ADDON ~= false or addons[Link.ADDON_FOLDER] ~= false end
    return groups.ADDON == true or addons[Link.ADDON_FOLDER] == true
end

local function tabName(tab)
    local n = type(tab) == "table" and tab.name
    if type(n) ~= "string" then return "?" end
    local g = _G[n]
    return type(g) == "string" and g or n
end

-- Pure. Where the allied /g goes in Chattynator: { {window, tab}, ... }, and the name of a tab of guild chat
-- that refuses addon lines (nil when none was passed over). `picked` names a window; nil is every window.
-- An empty list means: no window shows guild chat, or none takes the line (the caller prints it plain).
function Link.ChattyTargets(windows, picked)
    local out, refused = {}, nil
    if type(windows) ~= "table" then return out, nil end
    local list = {}
    if picked and type(windows[picked]) == "table" then list[1] = picked
    else for w = 1, #windows do list[#list + 1] = w end end
    for _, w in ipairs(list) do
        local tabs = type(windows[w].tabs) == "table" and windows[w].tabs or {}
        local found, passed = false, false
        for t, tab in ipairs(tabs) do
            if Link.ChattyShowsGuild(tab) then
                if Link.ChattyTakesOurs(tab) then
                    out[#out + 1] = { w, t }
                    found = true
                else
                    passed = true
                    refused = refused or tabName(tab)
                end
            end
        end
        -- Guild chat is read here (or the player named this window), in a tab that will not take the line: the
        -- first tab of the window that does.
        if not found and (passed or picked == w) then
            for t, tab in ipairs(tabs) do
                if Link.ChattyTakesOurs(tab) then
                    out[#out + 1] = { w, t }
                    break
                end
            end
        end
    end
    return out, refused
end

-- Called straight from this file: Chattynator names the line's addon by its caller's folder (debugstack).
local function chattyAdd(api, w, t, msg, r, g, b)
    api.AddMessageToWindowAndTab(w, t, msg, r, g, b)
end

-- The allied line into Chattynator's tabs; how many took it, nil when its API or settings are not readable.
local function drawChatty(guild, author, text, class, which)
    local C = _G.Chattynator
    local api = type(C) == "table" and type(C.API) == "table" and C.API
    if not api or type(api.AddMessageToWindowAndTab) ~= "function" then return nil end
    local targets = Link.ChattyTargets(Link.ChattyWindows(), Link.PickedChatFrame(which))
    if #targets == 0 then return nil end
    local line = Link.FormatPlain(guild, author, text, class, which)
    local r, g, b = Link.GuildChatColor()
    local n = 0
    for _, wt in ipairs(targets) do
        if pcall(chattyAdd, api, wt[1], wt[2], line, r, g, b) then n = n + 1 end
    end
    return n > 0 and n or nil
end

-- What the setting says for Chattynator: the guild tab that hides our lines, or nil.
function Link.ChattyWarning()
    local ui = Link.ChatUI()
    if not ui or ui.addon ~= "Chattynator" then return nil end
    local _, refused = Link.ChattyTargets(Link.ChattyWindows(), Link.PickedChatFrame())
    return refused
end

-- An allied /g line (the alliance's or the family's channel), into the chat as said above. How many frames took it.
-- `which`: the chat it is, "alliance" (by default) or "family" (#618): where the player sends it, and its tag.
function Link.DrawGuildLine(guild, author, text, class, lang, target, flags, lineID, guid, which)
    which = which or "alliance"
    local chat = GuildOS.AllianceChat
    if chat and chat.Route and GuildOS.db and chat:Route(which) == "off" then return 0 end
    local ui = Link.ChatUI()
    local plain = ui ~= nil
    local default = DEFAULT_CHAT_FRAME or _G.ChatFrame1
    if ui and ui.only == "default" then
        local n = drawChatty(guild, author, text, class, which)
        if n then return n end
        return drawIn(default, true, guild, author, text, class, lang, target, flags, lineID, guid, which) and 1 or 0
    end
    local picked = Link.PickedChatFrame(which)
    if picked then
        return drawIn(_G["ChatFrame" .. picked], plain, guild, author, text, class, lang, target, flags, lineID, guid,
            which) and 1 or 0
    end
    local n = 0
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        local f = _G["ChatFrame" .. i]
        if f and GuildOS.Compat.ChatFrameShows(f, "GUILD") and (not ui or frameOpen(i))
            and drawIn(f, plain, guild, author, text, class, lang, target, flags, lineID, guid, which) then
            n = n + 1
        end
    end
    if n == 0 and ui then
        n = drawIn(default, true, guild, author, text, class, lang, target, flags, lineID, guid, which) and 1 or 0
    end
    return n
end

-- For /gos ally status and gframe: where the allied /g goes now.
function Link.ChatOutputText()
    local ui = Link.ChatUI()
    local picked = Link.PickedChatFrame()
    local where
    if ui and ui.only == "default" then
        local targets, refused = Link.ChattyTargets(Link.ChattyWindows(), picked)
        if #targets > 0 then
            local parts = {}
            for _, wt in ipairs(targets) do parts[#parts + 1] = string.format("window %d tab %d", wt[1], wt[2]) end
            where = "Chattynator " .. table.concat(parts, ", ")
        else
            where = "the default chat window"
        end
        if refused then
            where = where .. string.format(" (its %s tab hides addon lines: tick %s in that tab's filter)", refused,
                Link.ADDON_FOLDER)
        end
    elseif picked then
        where = "chat window " .. picked
    else
        where = "every chat window that shows /g"
    end
    return string.format("allied /g drawn in: %s (%s)%s", where, ui and "plain lines" or "as /g",
        ui and (" · chat addon: " .. ui.name) or "")
end

-- Where a frame has no handler to replay through: the line as /g reads.
--- The colour the player's chat settings give guild lines (ChatTypeInfo.GUILD), the game's default green without them.
function Link.GuildChatColor()
    local info = type(ChatTypeInfo) == "table" and ChatTypeInfo.GUILD
    if type(info) == "table" and tonumber(info.r) and tonumber(info.g) and tonumber(info.b) then
        return info.r, info.g, info.b
    end
    return 0.25, 1.0, 0.25
end

-- `class` (a class file name, Link.ClassOf) colours the name as the game's /g does; without it, the line's own.
-- The guild's tag in front of an allied line, in its colour, as the player chose (#589): "[Guild] ", "[GdH] " or "".
-- In front of it, for the alliance's lines, the alliance's tag (#618), so they read apart from the family's even mixed
-- with /g: "[PDN · Corvos] " or "[PDN] " with the guild hidden. The family's carry only the guild: "[Netos] ", or
-- "[Family] " with the guild hidden.
-- GuildOS Lite has no AllianceChat: its chat tag (Lite/GuildWindow.lua, GuildOS.LiteChatTag) answers TagFor the same way,
-- and may ask for a dot in the guild's colour instead of a tag (IsDot).
function Link.TagText(guild, which)
    local chat = GuildOS.AllianceChat or GuildOS.LiteChatTag
    local tag = guild
    if chat and chat.IsDot and chat:IsDot() then
        tag = "\226\151\143"   -- a dot in the guild's colour: the guild told apart, the line kept short
    elseif chat and chat.TagFor then
        tag = chat:TagFor(guild)
    end
    local source
    if which == "family" then
        -- The family's lines carry only the guild (Daniel, 18/12): "[NdH]". The word comes back only when nothing else
        -- would mark the line (the guild's tag hidden), so a family line never reads as the player's own /g.
        if not tag or tag == "" then source = L["Family"] end
    elseif which == "alliance" then
        local cfg = Link:Config()
        source = cfg and cfg.tag or nil
    end
    if source and tag and tag ~= "" then
        tag = source .. " \194\183 " .. tag
    elseif source then
        tag = source
    end
    if not tag or tag == "" then return "" end
    return "|cff" .. GuildOS.Alliance.GuildColorHex(guild) .. "[" .. tag .. "]|r "
end

function Link.FormatPlain(guild, author, text, class, which)
    local name = Link.Speaker(author)
    if type(class) == "string" and GuildOS.ClassColors and GuildOS.ClassColors[class] then
        name = "|cff" .. GuildOS:GetClassColorHex(class) .. name .. "|r"
    end
    local who = Link.TagText(guild, which) .. "|Hplayer:" .. author .. "|h[" .. name .. "]|h"
    local head = (type(CHAT_GUILD_GET) == "string" and CHAT_GUILD_GET:find("%s", 1, true))
        and CHAT_GUILD_GET:format(who) or ("[" .. L["Guild"] .. "] " .. who .. ": ")
    return head .. text
end

-- The channel's raw lines and its join/leave notices never print: the
-- channel is the addon's wire, not a room.
function Link:_Filter(chanBaseName)
    local name = self:ChannelName()
    -- The lengths first: lowering every General line would allocate a string for each (audit D2).
    if name ~= nil and type(chanBaseName) == "string" and #chanBaseName == #name
        and chanBaseName:lower() == name:lower() then
        return true
    end
    -- The old key's channel, listened on for its 48 hours (specs/156 §4).
    return name ~= nil and self:IsPrevChannel(chanBaseName)
end

----------------------------------------------------------------------
-- The code, kept by the guild
----------------------------------------------------------------------
-- Pure. Does an incoming copy replace what is held? Only a newer revision.
function Link.Newer(held, rev)
    return (tonumber(rev) or 0) > (tonumber(held and held.rev) or 0)
end

function Link:_Changed()
    self._pact = nil
    self:LeaveStale()
    if self:Pact() then
        self:EnsureJoined()
    end
    if GuildOS.AllianceChat then GuildOS.AllianceChat:_Notify() end
end

-- An officer saves `line` for the guild (nil turns the alliance off). A
-- button click; the guild gets it at once over GUILD.
function Link:SetCode(line)
    if not GuildOS:IsOfficer() then
        return false, L["Only officers can do that."]
    end
    if not GuildOS:StillOnGuildDB() then
        return false, L["This character changed guild: type /reload first."]
    end
    if line then
        line = trim(line)
        local cfg = Link.Parse(line)
        local mine = GuildOS.Alliance:MyGuildName()
        if not cfg then
            return false, L["That is not an alliance code."]
        end
        if not mine or (not cfg.open and not cfg.guilds[mine]) then
            return false, L["The code does not name this guild."]
        end
        line = cfg.line
    end
    -- The guild master's note is what reaches a member with nobody online (issue #431).
    local wrote, note = self:_WriteNote(line)
    if not wrote and note then
        return false, note
    end
    local held = self:Store()
    local rev = math.max(GetServerTime(), (tonumber(held.rev) or 0) + 1)
    local by = GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName(), GetRealmName())
    -- An officer's own paste, even of the code the site ended, is the guild's to have.
    Link.ForgetGone()
    held.line, held.rev, held.by = line, rev, by
    held.note = wrote or nil
    if GuildOS.SyncService then
        GuildOS.SyncService:Publish("allylink", "set", { line = line, rev = rev, by = by }, { priority = "ALERT" })
    end
    self:_Changed()
    return true, wrote
end

-- The guild master's roster row: name and public note, or nil before the
-- roster has come in.
function Link.GuildMaster()
    for i = 1, (GetNumGuildMembers and GuildOS.RosterCount() or 0) do
        local name, _, rankIndex, _, _, _, note = GuildOS.RosterInfo(i)
        if rankIndex == 0 and name then
            if GuildOS.Compat.IsSecret(name, note) then return nil end
            return name, note or ""
        end
    end
    return nil
end

-- Write `line` (nil: take it out) in the guild master's public note. True when
-- it is there; false with a reason when the note holds ANOTHER code this
-- client cannot change, since that code would win at every member's login;
-- false and no reason when the note is out of reach (the game lets an addon
-- write notes on TBC Anniversary only, or no permission, or no roster yet):
-- the officer pastes it there by hand and the sync carries it meanwhile.
-- The listed form never goes in a note: it does not fit.
function Link:_WriteNote(line)
    if not GuildOS:StillOnGuildDB() then return false end
    local cfg = line and Link.Parse(line)
    if line and not (cfg and cfg.open) then
        return false
    end
    local gm, note = Link.GuildMaster()
    if not gm then
        return false
    end
    if Link.NoteLine(note) == line then
        return true   -- already there
    end
    local nextNote = Link.WithNoteLine(note, line)
    if GuildOS.Compat.CanEditPublicNote() and GuildOS.Compat.SetGuildPublicNote(gm, nextNote) then
        self._noteSeen = nil
        return true
    end
    if Link.NoteLine(note) then
        return false, L["The guild master's public note holds another alliance code. Put this one there in its place."]
    end
    return false
end

-- The guild master's note, read whenever the roster comes in: a code there is
-- the guild's, written by somebody the game let edit notes, and when the note
-- CHANGES it wins over the addon's copy. A code that WAS read from it and is
-- gone is a removal; a new guild master whose note holds none is not, until an
-- officer writes it there.
function Link:ReadGuildMasterNote()
    -- Another guild's roster against this db (#471): its note is not this code's, nor this code for its note.
    if not GuildOS:StillOnGuildDB() then return false end
    local gm, note = Link.GuildMaster()
    if not gm then
        return false
    end
    local seen = gm .. "\0" .. note
    if seen == self._noteSeen then
        return false
    end
    local sameGM = self._noteSeen and self._noteSeen:match("^([^%z]*)") == gm
    self._noteSeen = seen
    local line = Link.NoteLine(note)
    local held = self:Store()
    if not line and held.line and not sameGM then
        -- A new guild master, or a note that never held it: an officer's client
        -- that may write notes puts it there by itself, so nobody has to.
        self:_RepairNote()
        return false
    end
    if line then
        if held.line == line then
            held.note = true   -- the same code: nothing to hand on
            return false
        end
    elseif not held.note or not held.line or not sameGM then
        return false
    end
    held.line, held.by, held.note = line, Link.NOTE_BY, line and true or nil
    held.rev = math.max(GetServerTime(), (tonumber(held.rev) or 0) + 1)
    self:_Changed()
    return true
end

-- Where the game lets this client write notes (TBC Anniversary) and it is an
-- officer's: the guild's open code goes in the guild master's note when that
-- note holds no code at all. Never over another code, never the listed form.
function Link:_RepairNote()
    if not GuildOS:StillOnGuildDB() then return false end
    local held = self:Store()
    local cfg = held.line and Link.Parse(held.line)
    if not cfg or not cfg.open or not GuildOS:IsOfficer() or not GuildOS.Compat.CanEditPublicNote() then
        return false
    end
    local gm, note = Link.GuildMaster()
    if not gm or Link.Parse(note) then
        return false
    end
    if GuildOS.Compat.SetGuildPublicNote(gm, Link.WithNoteLine(note, cfg.line)) then
        held.note = true
        self._noteSeen = nil
        return true
    end
    return false
end

-- The site's code in the guild master's public note (decided by the maintainer, 2026-12-15; guildos-web specs/156
-- §4): an officer whose OWN block reads the site's code writes it there, over an old pasted code, so every member
-- reads it from the roster with nobody online (audit C2). When that officer's own block saw the alliance end, the
-- ended code is taken out (never another). Where the game lets no addon write notes (retail, WoW: Forever) nothing
-- is written: Link:NoteWants says what the officer pastes by hand. True when the note holds what the site says.
function Link:SiteToNote()
    self._noteWants = nil
    if not (GuildOS:IsOfficer() and GuildOS:StillOnGuildDB()) then return false end
    local site = self:SiteCode()
    if site == nil then return false end
    local gm, note = Link.GuildMaster()
    if not gm then return false end
    local inNote = Link.NoteLine(note)
    local Compat = GuildOS.Compat
    if site then
        if inNote == site.line then return true end
        if not Compat.CanEditPublicNote() then
            self._noteWants = site.line
            return false
        end
        -- One write per note and code: a refused one is not asked again on every roster event.
        local slot = gm .. "\0" .. tostring(note) .. "\0" .. site.line
        if self._noteTried == slot then return false end
        self._noteTried = slot
        if Compat.SetGuildPublicNote(gm, Link.WithNoteLine(note, site.line)) then
            self._noteSeen = nil
            return true
        end
        self._noteWants = site.line
        return false
    end
    local db = GuildOS.db
    local gone = db.allianceLinkSiteGoneOwn and db.allianceLinkSiteGone or nil
    if not gone or inNote ~= gone then return true end
    if Compat.CanEditPublicNote() and Compat.SetGuildPublicNote(gm, Link.WithNoteLine(note, nil)) then
        self._noteSeen = nil
        return true
    end
    return false
end

-- The site's code an officer should paste in the guild master's public note by hand (the game lets this client
-- write no note), or nil when the note holds it or this client has nothing to say about it.
function Link:NoteWants()
    return self._noteWants
end

-- A copy from the guild. `trusted` is an officer's own "set"; a relayed
-- "have" counts only when the officer it names is one on the roster.
function Link:_Take(d, sender, trusted)
    if type(d) ~= "table" or not GuildOS:StillOnGuildDB() or not Link.Newer(self:Store(), d.rev) then
        return false
    end
    local by = type(d.by) == "string" and d.by or nil
    if trusted then
        by = by or sender
    elseif not by then
        return false
    elseif by == Link.NOTE_BY then
        -- Relayed from the guild master's note: believed when our own copy of
        -- that note says the same, which needs the roster in.
        local gm, note = Link.GuildMaster()
        if not gm then
            self._pending = { d = d, sender = sender }
            return false
        end
        if Link.NoteLine(note) ~= d.line then
            return false
        end
    elseif not GuildOS:IsOfficerByName(by) then
        -- Right after login the roster is still empty and nobody reads as an
        -- officer: the copy waits for it instead of being lost (issue #431).
        if (GetNumGuildMembers and GetNumGuildMembers() or 0) == 0 then
            self._pending = { d = d, sender = sender }
        end
        return false
    end
    local line = type(d.line) == "string" and d.line or nil
    local mine = GuildOS.Alliance:MyGuildName()
    local cfg = line and Link.Parse(line)
    if line and (not cfg or not mine or (not cfg.open and not cfg.guilds[mine])) then
        return false
    end
    local held = self:Store()
    held.line, held.rev, held.by = cfg and cfg.line or nil, tonumber(d.rev), by
    if trusted then Link.ForgetGone() end   -- an officer's own "set", as SetCode
    self:_Changed()
    return true
end

function Link:OnSync(env, sender)
    local d = env and env.data
    -- The guild that speaks is not the db's (#471): nothing taken into it, nothing of it answered.
    if type(d) ~= "table" or not GuildOS:StillOnGuildDB() then return end
    if env.act == "set" then
        self:_Take(d, sender, true)
    elseif env.act == "have" then
        self._answered = (tonumber(d.rev) or 0)
        self:_Take(d, sender, false)
    elseif env.act == "site" then
        self:_TakeSite(d, sender)
    elseif env.act == "ask" then
        self:_AnswerSite(d.site, d.share)
        local held = self:Store()
        if Link.Newer(held, d.rev) then
            -- They hold something newer than ours: ask, and they answer.
            self:Ask()
            return
        end
        if not Link.Newer({ rev = d.rev }, held.rev) then
            return   -- nothing newer than what they hold
        end
        -- Wait a moment: whoever answers first saves everybody else the send.
        local want = tonumber(held.rev) or 0
        self._answered = nil
        GuildOS.Compat.After(math.random() * self.ANSWER_MAX, function()
            if (self._answered or -1) >= want then return end
            local now = self:Store()
            GuildOS.SyncService:Publish("allylink", "have", { line = now.line, rev = now.rev, by = now.by })
        end)
    end
end

function Link:Ask()
    local now = GetTime and GetTime() or 0
    if self._askedAt and now - self._askedAt < Link.ASK_GAP then
        return
    end
    if GuildOS.SyncService and IsInGuild and IsInGuild() and GuildOS:StillOnGuildDB() then
        self._askedAt = now
        local site = GuildOS.db.allianceLinkSite
        local holds = type(site) == "table" and type(site.line) == "string"
        GuildOS.SyncService:Publish("allylink", "ask", { rev = tonumber(self:Store().rev) or 0,
                                                         site = holds and site.line or "",
                                                         share = holds and Link.ShareKey(site.share) or nil })
        -- An officer logging in tells the guild what its own block says, once a session (#449): a member who
        -- logged in while no officer was on, and asked nobody, gets the code, or its end, now.
        if not self._toldSite and GuildOS:IsOfficer() then
            self._toldSite = true
            self:PublishSite()
        end
    end
end

-- What the panel offers: the line in force, or nil.
function Link:Suggest()
    local cfg = self:Config()
    if cfg and cfg.site then
        local held = GuildOS.db and GuildOS.db.allianceLink
        return held and held.line or nil   -- the site's key is never offered to copy
    end
    return cfg and cfg.line or nil
end

-- Where the code in force came from: "site" (this client's own block), "relay" (an officer's, for a member without
-- the companion), "note" (the guild master's public note), "pasted" (an officer), or nil with none.
function Link:Source()
    local cfg = self:Config()
    if not cfg then return nil end
    if cfg.site then
        local held = GuildOS.db and GuildOS.db.allianceLinkSite
        return (held and held.relayed) and "relay" or "site"
    end
    local held = self:Store()
    return held.by == Link.NOTE_BY and "note" or "pasted"
end

-- /gos ally status (#449): what to send the maintainer when the alliance fails. English, as the debug lines are.
-- Never the key: the channel's name, whether it is joined, the code's source and key version, the protocol, the
-- counts, the guilds heard and the last line of each.
function Link:StatusReport(at)
    at = at or GetServerTime()
    local out = {}
    local cfg = self:Config()
    local db = GuildOS.db or {}
    if not cfg then
        local gone = db.allianceLinkSiteGone and (" · site code ended at v" .. tostring(db.allianceLinkSiteGoneV or "?")) or ""
        out[1] = "alliance: none" .. gone .. " · companion block: " .. tostring(self:SiteCode() == nil and "none"
            or (self:SiteCode() and "names one" or "names none"))
        return out
    end
    local index = self:ChannelIndex()
    local err = self:JoinError()
    out[#out + 1] = string.format("alliance: %s [%s] · source: %s · key version: %s · protocol %d",
        tostring(cfg.name or cfg.tag), cfg.tag, tostring(self:Source()), tostring(cfg.version or "-"), Link.PROTO)
    local held, left = GuildOS.Compat.ChannelHeld(self:ChannelName())
    out[#out + 1] = string.format("channel: %s · joined: %s%s%s", tostring(self:ChannelName() or "-"),
        index and ("yes (#" .. index .. ")") or "no", err and (" · refused: " .. err.reason
        .. (Link.JOIN_REFUSED[err.reason] and " (not retried: /gos ally join)" or "")) or "",
        held and string.format(" · map messages held %ds", math.ceil(left)) or "")
    local off = Link.ChannelOffNote()
    if off then out[#out + 1] = off end
    local key = Link.ShareKey(self:Share())
    local parts = {}
    for i, item in ipairs(Link.SHARE_ITEMS) do parts[i] = item .. " " .. key:sub(2 * i - 1, 2 * i) end
    out[#out + 1] = "share (send/recv): " .. table.concat(parts, " · ")
        .. ((cfg.site and type(db.allianceLinkSite) == "table" and type(db.allianceLinkSite.share) == "table")
            and "" or " (defaults)") .. string.format(" · withheld %d", self.stats.withheld or 0)
    local chat = GuildOS.AllianceChat
    local prefs = chat and chat:Prefs() or {}
    local st = self.stats
    if Link.SharedPress() and GuildOS.Family and GuildOS.Family:Active() then
        out[#out + 1] = "one channel line a key press (probed): each /g goes on the family's channel or the alliance's, in turn"
    end
    out[#out + 1] = string.format("shared /g: %s · room: %s · sent %d · unsent %d · heard %d · shown %d · dropped %d",
        chat and chat.Route and tostring(chat:Route("alliance")) or "?", prefs.chat and "on" or "off",
        st.sent, st.unsent or 0, st.heard, st.shown, st.dropped)
    local e = st.echo
    out[#out + 1] = string.format("echo: sent %d · confirmed %d · lost %d · throttled %d%s · late %d · moved %d · twice %d",
        e.sent, e.confirmed, e.lost, e.throttled, self:OnePerPress() and " · one line a key press" or "",
        st.late or 0, st.moved or 0, st.twice or 0)
    if GuildOS.ChatRelay then out[#out + 1] = GuildOS.ChatRelay:StatusLine() end
    out[#out + 1] = Link.ClassText()
    local prev = self:Prev()
    if prev then
        local site = db.allianceLinkSite
        out[#out + 1] = string.format("old key's channel listened on until %s: %s",
            date("%Y-%m-%d %H:%M", site.prev.till), (GuildOS.Compat.ChannelId(prev.name) > 0) and "joined" or "not joined")
    end
    if self:NoteWants() then out[#out + 1] = "guild master's note: the site's code is not there (paste it by hand)" end
    out[#out + 1] = Link.ChatOutputText()
    local names, seen = {}, {}
    for name in pairs(self:Learned(cfg.tag)) do names[#names + 1] = name; seen[name] = true end
    for name in pairs(Link.last) do if not seen[name] then names[#names + 1] = name end end
    table.sort(names)
    if #names == 0 then out[#out + 1] = "guilds heard: none yet" end
    for _, name in ipairs(names) do
        local last = Link.last[name]
        out[#out + 1] = "  " .. name .. ": " .. (last and string.format("last %s %ds ago from %s (protocol %d)",
            last.kind == "A" and "room line" or "/g line", at - last.t, last.who, last.proto or 1) or "not heard this session")
    end
    return out
end

function Link:StatusLine()
    local s = self.stats
    return string.format("%s · sent %d · heard %d · shown %d · dropped %d",
        tostring(self:ChannelName() or "-"), s.sent, s.heard, s.shown, s.dropped)
end

----------------------------------------------------------------------
-- Lifecycle
----------------------------------------------------------------------
Link.ROSTER_GAP = 5   -- seconds between two reads of the guild master's note

local function rosterRead()
    GuildOS:SafeCall(function()
        Link:SyncSite()
        Link:ReadGuildMasterNote()
        Link:SiteToNote()
        local wait = Link._pending
        if wait and (GetNumGuildMembers and GetNumGuildMembers() or 0) > 0 then
            Link._pending = nil
            Link:_Take(wait.d, wait.sender, false)
        end
    end)
end

function Link:Initialize()
    GuildOS.Compat.HookChatSend(function(chatType, text)
        GuildOS:SafeCall(function() Link:OnPlayerChat(chatType, text) end)
    end)
    -- Every client carries the guild's /g where the channel takes addon messages (audit C1, Modules/ChatRelay.lua).
    if GuildOS.ChatRelay then
        GuildOS.ChatRelay:Register({
            id = "ally",
            ready = function() return Link:Active() and Link:ChannelIndex() ~= nil and Link:Shares("chat", "send") end,
            index = function() return Link:ChannelIndex() end,
            mine = function() return GuildOS.Alliance:MyGuildName() end,
            isChannel = function(base) return Link:_Filter(base) end,
            deliver = function(author, line)
                Link:_OnChannel(line, author, nil, nil, nil, nil, nil, nil, Link:ChannelName(), nil, nil, nil, true)
            end,
        })
    end
    -- A notice may come with no base name (arg9 empty, #466): then the "5. Name" of arg4 says whose it is.
    local function hide(_, _, _, _, _, chanString, _, _, _, _, chanBaseName)
        if (chanBaseName == nil or chanBaseName == "") and type(chanString) == "string"
            and not GuildOS.Compat.IsSecret(chanString) then
            chanBaseName = chanString:match("^%d+%.%s*(.+)$") or chanString
        end
        return Link:_Filter(chanBaseName)
    end
    for _, event in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE",
                              "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER" }) do
        GuildOS.Compat.AddChatFilter(event, hide)
    end
    -- The server's "too fast" answering one of our own timer sends, never the player's own line (#466).
    GuildOS.Compat.AddChatFilter("CHAT_MSG_SYSTEM", function(_, _, msg)
        if GuildOS.Compat.IsSecret(msg) then return false end
        return GuildOS.Compat.OwnChannelThrottle(msg) ~= nil
    end)
    local f = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_CHANNEL")
    GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_CHANNEL_NOTICE")
    GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_CHANNEL_JOIN")
    GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_CHANNEL_LEAVE")
    GuildOS.Compat.RegisterEvent(f, "PLAYER_ENTERING_WORLD")
    GuildOS.Compat.RegisterEvent(f, "GUILD_ROSTER_UPDATE")
    GuildOS.Compat.RegisterEvent(f, "PLAYER_GUILD_UPDATE")
    GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_SYSTEM")
    f:SetScript("OnEvent", function(_, event, ...)
        if event == "CHAT_MSG_SYSTEM" then
            local msg = ...
            if GuildOS.Compat.IsSecret(msg) then return end
            GuildOS:SafeCall(function() Link:_OnSystem(msg) end)
        elseif event == "CHAT_MSG_CHANNEL" then
            -- Every General and Trade line comes here: only the hidden channel's costs a table (audit D2).
            if not Link:_Filter((select(9, ...))) then return end
            local args = { ... }
            GuildOS:SafeCall(function() Link:_OnChannel(unpack(args, 1, 12)) end)
        elseif event == "CHAT_MSG_CHANNEL_JOIN" or event == "CHAT_MSG_CHANNEL_LEAVE" then
            local _, author, _, _, _, _, _, _, base, _, _, guid = ...
            if GuildOS.Compat.IsSecret(author, base) or not Link:_Filter(base) then return end
            GuildOS:SafeCall(function() Link:_OnPresence(event, author, base, guid) end)
        elseif event == "CHAT_MSG_CHANNEL_NOTICE" then
            local notice, _, _, channelString, _, _, _, _, base = ...
            if GuildOS.Compat.IsSecret(notice, channelString, base) then return end
            GuildOS:SafeCall(function() Link:_OnNotice(notice, (base ~= nil and base ~= "") and base or channelString) end)
        elseif event == "GUILD_ROSTER_UPDATE" or event == "PLAYER_GUILD_UPDATE" then
            -- Another guild now (#471): its channel is left at once, before anything reads this guild's roster.
            if event == "PLAYER_GUILD_UPDATE" then GuildOS:SafeCall(function() Link:_GuildChanged() end) end
            -- The guild master's row is a pass over the roster: at most one per ROSTER_GAP (audit D2).
            GuildOS:Coalesce("allylink.roster", Link.ROSTER_GAP, rosterRead)
        elseif not Link._asked then
            -- Once a session: whatever the guild has newer than ours (a code saved
            -- while we were away, or ours lost with a reinstall) comes now.
            Link._asked = true
            GuildOS.Compat.After(Link.ASK_DELAY, function()
                GuildOS:SafeCall(function() Link:LeaveForeign() end)
                GuildOS:SafeCall(function() Link:Ask() end)
            end)
        end
    end)
    if GuildOS.SyncService then
        GuildOS.SyncService:On("allylink", function(env, sender) Link:OnSync(env, sender) end)
    end
end

-- The alliance's channel, while the room is on, is the one a held join of ours may still go to (#494): an alliance
-- that ended, a key that changed or the room turned off while the join waited for the game's channels calls it off.
if GuildOS.RegisterOwnChannel then
    GuildOS:RegisterOwnChannel(function()
        if not GuildOS.db then return nil end
        local prefs = GuildOS.db.alliancePrefs
        if type(prefs) == "table" and prefs.chat == false then return nil end
        local name = Link:Active() and Link:ChannelName()
        local cfg = name and Link:Config()
        if cfg then return name, cfg.key end
        return nil
    end)
end
