----------------------------------------------------------------------
-- Guild OS - The guild family (guildos-web spec 127, issue #449)
--
-- A family is ONE community whose main guild overflows into branch guilds on the same Discord and world
-- ("Filhos da Horda", near its 1000, and "Netos da Horda"). Decided by the maintainer: one leadership, ranks
-- equivalent by index, one roster, one points pool kept by the addon (the site only reads it), and recruiting
-- that funnels into the branch while the main is full (the threshold is the site's).
--
-- WHERE IT COMES FROM: every GOSGILD1 the companion writes carries `family` (Family.Read holds it to its shape):
--   { v = 1, main, guilds = { { name, realm?, main?, self?, members, cap, recruits? } ... }, key, version,
--     ranks = { [branch] = { 10 ints } }, full?, recruitTo? }
-- main first, then the confirmed branches oldest first, five at most; `self` is the guild the block is for;
-- `ranks[branch][i + 1]` is the main's index for the branch's game rank i; `key` names the family's hidden
-- channel and `version` turns when a branch joins or leaves (a new key, so a new channel).
-- The last one the block named is kept (db.familySite), so a login before the block is readable keeps it, and a
-- read block that names none ends it. Members without the companion get it from the guild, as the alliance's code
-- (SyncService "family"): only an officer whose own client reads it sends it ("site"), the sync takes it from
-- officers only, it is checked again on receipt, and the newest (version, then the block's time) wins; its end
-- travels the same way ("gone"). A member asks at login ("ask").
--
-- WHAT IT DOES:
--   * The family's guilds are ours (Family:IsFamilyGuild, SameGuildName's comparison): the shared /g below, the
--     account's own characters in the other guilds (one person: Family:SamePerson / AltsOf), the badge in Members.
--   * Ranks are the main's (Family:MainRankOf): a branch's rank index maps through `ranks`, and the main's officer
--     rule (its officers' threshold, the main's clients say it on the channel) says who is an officer of the
--     family (Family:IsOfficer). Only for what travels on the family channel: the guild channel's checks stay as
--     they are (GuildOS:IsOfficerByName).
--   * Recruiting: while the main is full (`full`, `recruitTo`), a keyword whisper to a main's officer is answered
--     "<main> is full: you will be invited to <branch>", and the invite goes to the branch's officers as a job on
--     the channel ("inv"): one of them invites (the queue's key press, or WoW: Forever's /ginvite line to copy);
--     the main's officer is told whom to ask.
--   * Sending by hand (Family:Forward, #449 follow-up): a family officer sends any player to any other guild of the
--     family, full main or not ("fwd", the same job with its guild named; /gos family send, the right-click menu on a
--     name, the join requests' Send). The receiving officers take it only from a family officer, behind their own key
--     press or click, through the bans; the sender is told whether an officer of that guild was heard to take it.
--     Where the channel takes no addon message (WoW: Forever, #466) the job goes as a line of the channel from that
--     key press or click instead (Family:SayJob), the way the family's /g does, and is read with the same checks.
--   * THE FAMILY CHANNEL, the alliance's technique (Modules/AllianceLink.lua, GreenWall's): a hidden channel with
--     a password, "GOSF" .. twelve base-36 characters of the key's hash (Family.ChannelNameFor: 16 of the 31 the
--     game keeps), its password sixteen more of other hashes of it (Family.ChannelPasswordFor), taken out of every chat frame. Every member carries their own /g there
--     inside the key press that sends it (AllianceLink's Compat.HookChatSend, one budget of lines for both channels), and whoever is in another family guild draws it as
--     /g (Compat.ReplayChatEvent, the guild's name as a tag, the speaker in their class colour; the guild chat's
--     own colour where the frame takes no replay; AllianceLink.DrawGuildLine, which also serves Chattynator and Ellesmere Chat, #540). No share switches: on by default, the player's switch hides it
--     (Settings › Chat, /gos family gchat). Our own guild's lines are never drawn (the game already did), nor our
--     own echo, nor an ignored player's, nor anything the client keeps secret.
--     Other kinds ride the same channel as addon messages (PREFIX, Family:OnMessage / Family:Send): "hi" (once a
--     session, and once back to somebody new from an officer: the sender's rank, the main officers' threshold, which
--     nothing reads (a claim never moves it), and, only with the player's consent in Settings › Privacy, the account's characters in the family),
--     "inv" (the invite job: always behind the branch officer's key press or click, as the asker's request, with the
--     auto-invite on and its filters), "fwd" (an officer's hand-off by hand: the name and the guild's index, taken only
--     from a family officer) and "took" (an officer took a job: the others drop it). The points pool will be another kind. A guild in an alliance too keeps both: one key press's
--     lines are shared between the two channels, and a line heard on both is drawn once (Family.Seen).
--
-- HONEST LIMITS: who runs no Guild OS neither sees nor is seen; the key is readable by every member of every
-- guild of the family; a line sent by a macro does not cross. What a sender of ANOTHER family guild says of its
-- guild and rank is its own claim (only ours is checked against our roster): enough for the chat and the invite
-- jobs, not for the points (their PR has to verify it).
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local Family = {}
GuildOS.Family = Family
local L = GuildOS.L

Family.V          = 1
Family.MAX_GUILDS = 5
Family.NAME_CHARS = 64      -- characters of a guild's name (the site's rule)
Family.NAME_BYTES = 256     -- and bytes, four a character at most
Family.KEY_LEN    = 32
Family.RANKS      = 10
Family.COUNT_MAX  = 100000  -- members or cap: above this it is no guild of the game
Family.ID_MAX     = 2147483647
Family.PREFIX     = "GuildOSFam"   -- 10 bytes, under the game's 16
Family.PROTO      = "1"
Family.MSG_MAX    = 255
Family.LINE_MARK  = "~"     -- a job carried as a line of the channel (Family.JobLine): never the first byte of a /g line
Family.LINE_KINDS = { fwd = true }   -- the kinds a line may carry (Family:_OnAddon); Modules/FamilyHealth.lua adds "ping"
Family.CHANNEL_HASH_LEN = 6
Family.JOIN_GAP   = 15      -- seconds between two joins
Family.JOIN_RETRY = 20      -- the watchdog
Family.UI_GAP     = 5
Family.ASK_DELAY  = 14      -- seconds after login before asking the guild
Family.HI_DELAY   = 25      -- and before saying hello on the channel
Family.ANSWER_MAX = 4
Family.ASK_GAP    = 30
Family.GONE_TELL  = 30 * 86400
Family.FWD_SAME   = 120     -- seconds a forward of one name from one sender is the same job (it comes two ways)
Family.SENDER_GAP = 2       -- seconds between two addon messages of one kind from one sender
Family.HEARD_MAX  = 1000
Family.ALT_MAX    = 10      -- characters a "hi" names
Family.ALT_KEEP   = 2000    -- senders whose account is remembered
Family.ALT_TTL    = 60 * 86400
Family.ROSTER_TTL = 30      -- seconds a read of our roster's ranks is good for
Family.THROTTLE_HOLD = 5
Family.GUILD_SETTLE = 60    -- seconds the guild may read as none before its channel is left
Family.DUP_WINDOW = 10      -- seconds a /g line drawn from one channel keeps its copy on the other from drawing
Family.DUP_MAX    = 200
Family.HI_REPLY_GAP = 30    -- seconds between two hellos sent back to somebody new
Family.HI_REPLY_MAX = 5     -- seconds an officer waits, at random, before answering one
Family.ASK_EVERY  = 600     -- seconds between two asks while no family is held (ADR-0049)
Family.HAVE_MAX   = 6       -- seconds a member waits, at random, past the officers' ANSWER_MAX, before handing on its copy
Family.PENDING_TTL = 600    -- seconds a copy that could not be checked yet (roster not in) waits for the roster
Family.ONLINE_ASK = 20      -- seconds after an officer of ours comes online before asking (their addon loads first)
Family.NOTICE_OK = { YOU_JOINED = true, YOU_CHANGED = true, YOU_LEFT = true, SUSPENDED = true, THROTTLED = true }
Family.JOIN_REFUSED = { WRONG_PASSWORD = true, BANNED = true, INVALID_NAME = true, TOO_MANY_CHANNELS = true }
Family.CHANNEL_CAP = 10     -- channels a character may be in: under it, a "too many channels" refusal is tried again
Family.ECHO_WAIT  = 6       -- seconds a /g part we sent has to come back to us from the channel before it reads lost
Family.ECHO_MAX   = 40      -- parts waiting for their echo at most
Family.OLD_VERSION = "2.15.1"   -- clients older than this draw the shared /g in fewer chat addons (2.13.2, 2.15.1)
-- Why a /g line of the family was not drawn here, or not delivered from here (the Family tab, /gos family status).
Family.DROPS = { "code", "hidden", "ignored", "duplicate", "undrawn", "throttled", "lockdown", "unsent" }

Family.stats = { sent = 0, unsent = 0, heard = 0, shown = 0, dropped = 0, withheld = 0, msgs = 0, msgDropped = 0,
                 drop = {}, echo = { sent = 0, confirmed = 0, lost = 0 } }
for _, k in ipairs(Family.DROPS) do Family.stats.drop[k] = 0 end
Family.last = {}            -- [guild] = { t, who }: the last line heard of each guild (db.familyLast keeps it, Family:LastHeard)
Family.versions = {}        -- [speaker] = { v, g, t }: the version a "hi" said (2.16.15+), this session
Family.versionsN = 0
Family.pending = {}         -- /g parts sent and not echoed yet: { text, i, send, t }
Family.heard = {}           -- [speaker] = { g = guild index, r = rank, t }: who said something on the channel
Family.heardN = 0
Family.handlers = {}

local B36 = "0123456789abcdefghijklmnopqrstuvwxyz"
local function link() return GuildOS.AllianceLink end
local function now() return (GetServerTime and GetServerTime()) or 0 end
local function clock() return (GetTime and GetTime()) or 0 end

----------------------------------------------------------------------
-- Pure. Pinned by tools/family.lua
----------------------------------------------------------------------

-- A guild's name as the block may carry it: a string of 1 to NAME_CHARS characters, one line, no bar, no control
-- character, not only spaces. Refused (nil), never cut.
function Family.Name(v)
    if type(v) ~= "string" or v == "" or #v > Family.NAME_BYTES or v:find("[|%c]") or not v:find("%S") then
        return nil
    end
    if GuildOS:Utf8Len(v) > Family.NAME_CHARS then return nil end
    return v
end

local function int(v, lo, hi)
    if type(v) ~= "number" or v ~= v or v ~= math.floor(v) or v < lo or v > hi then return nil end
    return v
end

-- Ten whole numbers 0..9, or nil.
function Family.Ranks(v)
    if type(v) ~= "table" or #v ~= Family.RANKS then return nil end
    local out = {}
    for i = 1, Family.RANKS do
        out[i] = int(v[i], 0, Family.RANKS - 1)
        if not out[i] then return nil end
    end
    for k in pairs(v) do
        if type(k) ~= "number" then return nil end
    end
    return out
end

-- Pure. GOSGILD1's `family` held to its shape, or nil (the whole of it: a family half read is no family).
-- `mine` (optional) is this client's guild: a family that does not name it is not ours. The answer keeps the
-- contract's shape (so it reads again as itself: the relay sends it as it is), plus `mine` (the guild of the
-- list that is ours, by its name there) and `ranks` keyed by the list's names. An entry of `ranks` for a guild
-- the list does not name, or for the main, is left out; `recruitTo` without `full`, or naming the main or no
-- guild of the list, too.
function Family.Read(v, mine)
    if type(v) ~= "table" or v.v ~= Family.V then return nil end
    local main = Family.Name(v.main)
    local key = type(v.key) == "string" and #v.key == Family.KEY_LEN and not v.key:find("[^A-Za-z0-9]") and v.key or nil
    local version = int(v.version, 1, Family.ID_MAX)
    if not (main and key and version) or type(v.guilds) ~= "table" then return nil end
    local n = #v.guilds
    if n < 2 or n > Family.MAX_GUILDS then return nil end
    local out = { v = Family.V, main = main, key = key, version = version, guilds = {}, ranks = {} }
    local mains, selves, recruits = 0, 0, 0
    for i = 1, n do
        local g = v.guilds[i]
        if type(g) ~= "table" then return nil end
        local name = Family.Name(g.name)
        if not name then return nil end
        for _, o in ipairs(out.guilds) do
            if GuildOS.SameGuildName(o.name, name) then return nil end
        end
        local realm
        if g.realm ~= nil then
            realm = Family.Name(g.realm)
            if not realm then return nil end
        end
        local members = g.members ~= nil and int(g.members, 0, Family.COUNT_MAX) or nil
        local cap = g.cap ~= nil and int(g.cap, 1, Family.COUNT_MAX) or nil
        if (g.members ~= nil and not members) or (g.cap ~= nil and not cap) then return nil end
        for _, flag in ipairs({ "main", "self", "recruits" }) do
            if g[flag] ~= nil and type(g[flag]) ~= "boolean" then return nil end
        end
        local og = { name = name, realm = realm, members = members, cap = cap,
                     main = g.main == true or nil, self = g.self == true or nil, recruits = g.recruits == true or nil,
                     -- the name the guild chose for the chat (#685); one out of shape is passed over, never the block
                     short = GuildOS.Alliance and GuildOS.Alliance.ReadShort and GuildOS.Alliance.ReadShort(g.short) or nil }
        if og.main then mains = mains + 1 end
        if og.self then selves = selves + 1 end
        if og.recruits then recruits = recruits + 1 end
        out.guilds[i] = og
    end
    -- The main first, and only it; one guild the block is for at most; one branch taking newcomers at most.
    if mains ~= 1 or not out.guilds[1].main or not GuildOS.SameGuildName(out.guilds[1].name, main) then return nil end
    if selves > 1 or recruits > 1 or out.guilds[1].recruits then return nil end
    out.main = out.guilds[1].name
    -- Ours: the guild the block says it is for, which must be this client's when it is known.
    for _, g in ipairs(out.guilds) do
        if g.self then out.mine = g.name end
    end
    if mine ~= nil then
        local found
        for _, g in ipairs(out.guilds) do
            if GuildOS.SameGuildName(g.name, mine) then found = g.name end
        end
        if not found or (out.mine and out.mine ~= found) then return nil end
        out.mine = found
    end
    if type(v.ranks) == "table" then
        for name, r in pairs(v.ranks) do
            local g = type(name) == "string" and Family.GuildOf(out, name)
            local ranks = g and not g.main and Family.Ranks(r)
            if ranks then out.ranks[g.name] = ranks end
        end
    elseif v.ranks ~= nil then
        return nil
    end
    -- The key before the last turn (guildos-web specs/156 §4), listened on until `until`: additive, one out of shape
    -- is left out, never the family.
    local p = type(v.prev) == "table" and v.prev or nil
    local pkey = p and type(p.key) == "string" and #p.key == Family.KEY_LEN and not p.key:find("[^A-Za-z0-9]") and p.key or nil
    local till = p and int(p["until"], 1, 4294967295)
    if pkey and till and pkey ~= key then out.prev = { key = pkey, till = till } end
    if v.full == true then
        out.full = true
        local to = Family.Name(v.recruitTo)
        local g = to and Family.GuildOf(out, to)
        if g and not g.main then out.recruitTo = g.name end
    end
    return out
end

-- Pure. The entry of `fam`'s list that is `name` (SameGuildName), and its index; nil when it is none.
function Family.GuildOf(fam, name)
    if type(fam) ~= "table" or type(fam.guilds) ~= "table" or type(name) ~= "string" then return nil end
    for i, g in ipairs(fam.guilds) do
        if GuildOS.SameGuildName(g.name, name) then return g, i end
    end
    return nil
end

-- Pure. The main's rank index for `guild`'s game rank `rankIndex` (0-based): itself in the main, `ranks` in a
-- branch; nil for a branch the site sent no ranks for, a rank out of 0..9, or a guild of no family.
function Family.MainRank(fam, guild, rankIndex)
    local g = Family.GuildOf(fam, guild)
    rankIndex = int(rankIndex, 0, Family.RANKS - 1)
    if not g or not rankIndex then return nil end
    if g.main then return rankIndex end
    local ranks = fam.ranks and fam.ranks[g.name]
    return ranks and ranks[rankIndex + 1] or nil
end

-- Pure. Whether `guild`'s rank `rankIndex` is an officer of the family: its main rank is 0..`mainMax` (the main's
-- officer rule).
function Family.IsOfficerRank(fam, guild, rankIndex, mainMax)
    local r = Family.MainRank(fam, guild, rankIndex)
    return r ~= nil and r <= (int(mainMax, 0, Family.RANKS - 1) or 1)
end

-- Pure. The branch newcomers go to while the main is full, and the main: (recruitTo, main), or nil.
function Family.Recruit(fam)
    if type(fam) ~= "table" or not fam.full or not fam.recruitTo then return nil end
    return fam.recruitTo, fam.main
end

-- Pure. The family's hidden channel: "GOSF" and twelve base-36 characters of two hashes of the key (letters and
-- digits only: the game refuses "-" in a channel's name), 16 characters, under the 31 the game keeps.
local function b36(n, len)
    local out = ""
    for _ = 1, len do
        local d = n % 36
        out = B36:sub(d + 1, d + 1) .. out
        n = (n - d) / 36
    end
    return out
end
function Family.ChannelNameFor(key)
    local H = GuildOS.Alliance.Hash
    key = tostring(key or "")
    return "GOSF" .. b36(H("fam\0" .. key), Family.CHANNEL_HASH_LEN) .. b36(H("fam2\0" .. key), Family.CHANNEL_HASH_LEN)
end

-- Pure. The channel's password: sixteen base-36 characters of three other hashes of the key, never the key itself.
function Family.ChannelPasswordFor(key)
    local H = GuildOS.Alliance.Hash
    key = tostring(key or "")
    return b36(H("fampw\0" .. key), 6) .. b36(H("fampw2\0" .. key), 6) .. b36(H("fampw3\0" .. key), 4)
end

-- Pure. A guild of the family named by its three-character code on a /g line (AllianceLink.Code), and by the name
-- the line says (protocol 2) when it says one: that name must be the code's, and a guild of the family. Two
-- guilds of the list with one code are both refused: the lines of one would show under the other.
function Family.GuildOfLine(fam, code, said)
    if type(fam) ~= "table" or type(code) ~= "string" then return nil end
    local Code, found = link().Code, nil
    if said then
        local g = Family.GuildOf(fam, said)
        if not g or Code(g.name) ~= code then return nil end
    end
    for _, g in ipairs(fam.guilds) do
        if Code(g.name) == code then
            if found then return nil end
            found = g.name
        end
    end
    return found
end

-- Pure. An addon message on the family channel: "1\t<kind>\t<version>\t<guild index>\t<rank>[\t<field>...]",
-- the sender's guild by its place in the list (every client of the channel holds the same one), cut to MSG_MAX
-- by dropping whole fields from the end. Fields hold no tab and no newline.
function Family.EncodeMsg(kind, version, gi, rank, fields)
    local head = table.concat({ Family.PROTO, kind, tostring(version), tostring(gi), tostring(rank or "-") }, "\t")
    local out = head
    for _, f in ipairs(fields or {}) do
        f = tostring(f):gsub("[%c]", "")
        if #out + 1 + #f > Family.MSG_MAX then break end
        out = out .. "\t" .. f
    end
    return out
end

-- Pure. A message as a line of the family channel, for where the channel takes no addon message (Family:SayJob): its
-- text behind LINE_MARK, the tabs (a chat line carries none) as LINE_MARK too. No field holds one: a job carries a
-- name of a character's shape (Family.InviteName) and numbers.
function Family.JobLine(text)
    return Family.LINE_MARK .. (tostring(text):gsub("\t", Family.LINE_MARK))
end

-- Pure. The message a channel line carries (Family.JobLine), or nil: a /g line ("g", "G") or anything else.
function Family.LineJob(msg)
    if type(msg) ~= "string" or msg:sub(1, 1) ~= Family.LINE_MARK then return nil end
    return (msg:sub(2):gsub(Family.LINE_MARK, "\t"))
end

-- Pure. (kind, version, guild index, rank or nil, fields) of a message, or nil when it is none of ours.
function Family.DecodeMsg(text)
    if type(text) ~= "string" or #text > Family.MSG_MAX then return nil end
    local parts, pos = {}, 1
    while true do
        local tab = text:find("\t", pos, true)
        parts[#parts + 1] = text:sub(pos, (tab or 0) - 1)
        if not tab then break end
        pos = tab + 1
    end
    if parts[1] ~= Family.PROTO or #parts < 5 then return nil end
    local kind = parts[2]:match("^%l+$")
    local version = tonumber(parts[3]:match("^%d+$") or "")
    local gi = tonumber(parts[4]:match("^%d$") or "")
    local rank = parts[5] ~= "-" and tonumber(parts[5]:match("^%d$") or "") or nil
    if not kind or #kind > 8 or not version or not gi or gi < 1 or gi > Family.MAX_GUILDS
       or (parts[5] ~= "-" and not rank) then
        return nil
    end
    local fields = {}
    for i = 6, #parts do fields[#fields + 1] = parts[i] end
    return kind, version, gi, rank, fields
end

----------------------------------------------------------------------
-- The family in force
----------------------------------------------------------------------
local function myGuild()
    local name = GetGuildInfo and GetGuildInfo("player")
    if type(name) ~= "string" or name == "" or GuildOS.Compat.IsSecret(name) then return nil end
    return name
end

-- What this client's own block says now: (family) when it names one this guild is in, (false) when a block was read
-- and names none, (nil) when there is no block, or its field is not the contract's (read as saying nothing).
-- A block that names none ends the family only once a second block, of a later hour, names none too (ADR-0049): a site
-- that failed to build the family for one poll sends the block without it, and one read of that ended the family for
-- every member online. Until then it says nothing (nil).
function Family:SiteFamily()
    local I = GuildOS.CompanionImport
    local block = I and I.GuildBlock and I:GuildBlock()
    if type(block) ~= "table" then return nil end
    local db = GuildOS.db
    if block.family == nil then
        if type(db) ~= "table" then return nil end
        local at, mine = GuildOS.Finite(block.at) or 0, myGuild()
        local m = type(db.familyMissing) == "table" and db.familyMissing or nil
        if not m or m.guild ~= mine or type(m.at) ~= "number" or at < m.at then
            db.familyMissing = { guild = mine, at = at }
            return nil
        end
        if at > m.at then return false end
        return nil
    end
    if type(db) == "table" and db.familyMissing ~= nil then db.familyMissing = nil end
    if self._readOf ~= block.family or self._readGuild ~= myGuild() then
        self._readOf, self._readGuild = block.family, myGuild()
        self._read = Family.Read(block.family, self._readGuild)
        if self._read then self._read.at = GuildOS.Finite(block.at) end
    end
    return self._read
end

-- The family in force: this client's block's, or an officer's relay of it; nil with none. Never one that does not
-- name this client's guild (a guild renamed, a db carried over).
function Family:Get()
    -- The db is the guild's the character logged in with (#471): after a guild change mid-session it holds another
    -- guild's family, not in force here (and the channel is left: LeaveStale). Nothing is wiped.
    if not GuildOS:StillOnGuildDB() then return nil end
    local db = GuildOS.db
    local fam = db and type(db.familySite) == "table" and db.familySite or nil
    if not fam or type(fam.guilds) ~= "table" or type(fam.key) ~= "string" then return nil end
    local mine = myGuild()
    if not mine then return nil end
    if self._mineOf ~= fam or self._mineName ~= mine then
        local g = Family.GuildOf(fam, mine)
        self._mineOf, self._mineName, self._mineEntry = fam, mine, g and g.name or false
    end
    if not self._mineEntry then return nil end
    return fam
end

function Family:Active()
    return self:Get() ~= nil
end

-- The family's guilds, main first: { { name, realm?, main?, self?, members?, cap?, recruits? } }; empty with none.
function Family:Guilds()
    local fam = self:Get()
    return fam and fam.guilds or {}
end

-- Whether `name` is a guild of the family (ours included), by SameGuildName's comparison.
function Family:IsFamilyGuild(name)
    local fam = self:Get()
    return fam ~= nil and Family.GuildOf(fam, name) ~= nil
end

-- Whether `name` is another guild of the family than ours.
function Family:IsOtherGuild(name)
    local fam = self:Get()
    local g = fam and Family.GuildOf(fam, name)
    return g ~= nil and g.name ~= self._mineEntry
end

-- The list's name of our guild, or nil.
function Family:Mine()
    return self:Get() and self._mineEntry or nil
end

function Family:IsMain()
    local fam = self:Get()
    return fam ~= nil and self._mineEntry == fam.main
end

-- The main's rank index for `guild`'s game rank `rankIndex`, or nil.
function Family:MainRankOf(guild, rankIndex)
    return Family.MainRank(self:Get(), guild, rankIndex)
end

-- Whether the main is at or past the site's threshold.
function Family:Full()
    local fam = self:Get()
    return fam ~= nil and fam.full == true
end

-- The branch newcomers go to while the main is full, or nil.
function Family:RecruitTo()
    return (Family.Recruit(self:Get()))
end

-- (branch, main) when this client's guild is the full main and a whisper for an invite goes to the branch.
function Family:Redirect()
    local fam = self:Get()
    local to, main = Family.Recruit(fam)
    if not to or self._mineEntry ~= main then return nil end
    return to, main
end

-- Whether this client's guild is the main, full, with no branch named for newcomers: nothing is invited into it.
function Family:MainFull()
    local fam = self:Get()
    return fam ~= nil and fam.full == true and not fam.recruitTo and self._mineEntry == fam.main
end

-- The main's officer threshold: ours in the main; in a branch 1 (the guild master and the first officer rank). What
-- the main's clients say of it on the channel is their word and never moves it either way: widened, anybody could
-- become an officer; narrowed, a forged hello would drop every real officer's job (review of c72e0dc).
function Family:MainOfficerMax()
    local fam = self:Get()
    if fam and self._mineEntry == fam.main then
        return (GuildOS.db.settings and GuildOS.db.settings.officerMaxRank) or 1
    end
    return 1
end

-- Whether `guild`'s rank `rankIndex` is an officer of the family (the main's rule, through `ranks`).
function Family:IsOfficer(guild, rankIndex)
    local fam = self:Get()
    return fam ~= nil and Family.IsOfficerRank(fam, guild, rankIndex, self:MainOfficerMax())
end

-- Our roster's rank of each member key, read at most once a ROSTER_TTL (only when a family message asks).
function Family:_RosterRanks()
    local t = clock()
    if self._ranks and self._ranksAt and t - self._ranksAt < Family.ROSTER_TTL then return self._ranks end
    local out = {}
    for i = 1, (GetNumGuildMembers and GetNumGuildMembers() or 0) do
        local name, _, rankIndex = GetGuildRosterInfo(i)
        if type(name) == "string" and not GuildOS.Compat.IsSecret(name, rankIndex) then
            out[GuildOS:KeyOfRosterName(name)] = rankIndex
        end
    end
    self._ranks, self._ranksAt = out, t
    return out
end

-- The sender of a family message, held to what this client can check: a sender on our roster is of our guild, at
-- its roster rank, whatever it claims; one that claims our guild and is not on it is refused; one of another
-- family guild is believed (the honest limit above). Returns (guild name, rank or nil) or nil.
function Family:Sender(sender, gi, rank)
    local fam = self:Get()
    local g = fam and fam.guilds[gi]
    local key = GuildOS:SenderKey(sender)
    if not g or not key then return nil end
    local ranks = self:_RosterRanks()
    local ours = ranks[key]
    if ours ~= nil then return self._mineEntry, ours end
    if g.name == self._mineEntry then return nil end
    return g.name, rank
end

-- Whether a forward's sender is an officer of the family. The main's own threshold where we are the main; a branch
-- knows none (MainOfficerMax's 1), so a sender of the main may say it (`said`, the job's third field): its rank is
-- its own word already, and the job still waits for this officer's click. Without it a main officer of rank 2 under
-- a threshold of 2 could send (CanForward) and every branch dropped the job.
function Family:ForwardFromOfficer(sender, gi, rank, said)
    local fam = self:Get()
    local guild, r = self:Sender(sender, gi, rank)
    if not (fam and guild) then return false end
    local max = self:MainOfficerMax()
    if not self:IsMain() and guild == fam.main then
        max = math.max(max, int(tonumber(said), 0, Family.RANKS - 1) or 0)
    end
    return Family.IsOfficerRank(fam, guild, r, max)
end

-- Whether a family message's sender is an officer of the family, by the rank Family:Sender gave.
function Family:IsOfficerByName(sender, gi, rank)
    local guild, r = self:Sender(sender, gi, rank)
    return guild ~= nil and self:IsOfficer(guild, r)
end

----------------------------------------------------------------------
-- The site's family, and the guild's relay of it
----------------------------------------------------------------------
local function sameFamily(a, b)
    if not (a and b) or a.key ~= b.key or a.version ~= b.version or a.main ~= b.main or a.full ~= b.full
       or a.recruitTo ~= b.recruitTo or #a.guilds ~= #b.guilds then
        return false
    end
    local ap, bp = type(a.prev) == "table" and a.prev or nil, type(b.prev) == "table" and b.prev or nil
    if (ap == nil) ~= (bp == nil) or (ap and (ap.key ~= bp.key or ap.till ~= bp.till)) then return false end
    for i, g in ipairs(a.guilds) do
        local o = b.guilds[i]
        if g.name ~= o.name or g.members ~= o.members or g.cap ~= o.cap or g.recruits ~= o.recruits then return false end
    end
    for name, r in pairs(a.ranks or {}) do
        local o = b.ranks and b.ranks[name]
        if not o then return false end
        for i = 1, Family.RANKS do if r[i] ~= o[i] then return false end end
    end
    for name in pairs(b.ranks or {}) do
        if not (a.ranks and a.ranks[name]) then return false end
    end
    return true
end
Family.Same = sameFamily

-- The end the guild saw, { version, key }, or nil: a family is itself by its key first (a new family with another key
-- restarts its versions), then by its version.
local function goneOf(db)
    local g = db and db.familyGone
    if type(g) ~= "table" or type(g.key) ~= "string" or not int(g.version, 1, Family.ID_MAX) then return nil end
    return g
end
Family.GoneOf = goneOf

-- Pure. Whether the end `gone` ({ version, key, at? }) covers `fam`: the same key, at that version or older, and, when
-- both say their block's hour, from a block no newer than the end's (ADR-0049): the site naming the family again after
-- an end (a poll that failed to build it) brings it back, an old copy of it never does.
function Family.Ended(gone, fam)
    if not (type(gone) == "table" and type(fam) == "table" and gone.key == fam.key
            and type(fam.version) == "number" and fam.version <= (gone.version or 0)) then
        return false
    end
    local ga, fa = tonumber(gone.at), tonumber(fam.at)
    return not (ga and fa and fa > ga)
end

-- Pure. Whether copy `a` ({ key, version, at }) is newer than `b`, as a receiver takes it: with another key, from a
-- newer block (the same hour: the higher version, the key turned within it); with the same key, a higher version, or
-- the same one from a newer block. Nothing is newer than itself; anything is newer than no copy.
function Family.Newer(a, b)
    if type(a) ~= "table" or type(a.key) ~= "string" then return false end
    if type(b) ~= "table" or type(b.key) ~= "string" then return true end
    local av, bv, aa, ba = tonumber(a.version) or 0, tonumber(b.version) or 0, tonumber(a.at) or 0, tonumber(b.at) or 0
    if a.key ~= b.key then return aa > ba or (aa == ba and av > bv) end
    return av > bv or (av == bv and aa > ba)
end

-- Brings the family held up to this client's block. True when it changed.
function Family:SyncSite()
    local db = GuildOS.db
    if not db or not GuildOS:StillOnGuildDB() then return false end
    local site = self:SiteFamily()
    if site == nil then return false end
    local held = db.familySite
    if site then
        local by = GuildOS:IsOfficer() and GuildOS.Compat.PlayerName() or nil
        if type(held) == "table" and sameFamily(held, site) then
            if held.relayed then held.relayed = nil end
            held.at = site.at or held.at
            held.by = by
            return false
        end
        site.by = by
        db.familySite = site
        db.familyGone, db.familyGoneOwn, db.familyGoneAt = nil, nil, nil
    else
        if type(held) ~= "table" then return false end
        db.familySite = nil
        if not held.relayed then
            -- The end's hour is the first block that named none (SiteFamily): a copy from an older block stays out.
            local m = type(db.familyMissing) == "table" and db.familyMissing or nil
            db.familyGone, db.familyGoneOwn, db.familyGoneAt = { version = held.version, key = held.key, at = m and m.at }, true, now()
        end
    end
    self:_Changed()
    self:PublishSite()
    return true
end

-- An officer whose own block reads it tells the guild: the family, or its end (only one its own block saw end).
function Family:PublishSite()
    local SS = GuildOS.SyncService
    if not (SS and GuildOS:IsOfficer() and GuildOS:StillOnGuildDB()) then return false end
    local site = self:SiteFamily()
    if site == nil then return false end
    if site then
        SS:Publish("family", "site", { f = site, at = site.at }, { priority = "ALERT" })
        return true
    end
    local db = GuildOS.db
    local gone = goneOf(db)
    if not (gone and db.familyGoneOwn) or now() - (tonumber(db.familyGoneAt) or 0) > Family.GONE_TELL then
        return false
    end
    SS:Publish("family", "site", { gone = { version = gone.version, key = gone.key, at = gone.at } }, { priority = "ALERT" })
    return true
end

-- A copy of the family from the guild: an officer's relay ("site", `issuer` nil: the sender is the officer), or a
-- member handing on the one it holds ("have", ADR-0049: `issuer` is the officer the copy names, d.by). Either way it
-- counts only when that officer is one on our roster; one that cannot be checked yet (the roster not in, the officers'
-- threshold not heard yet) waits for the roster (Family:_RetryPending) instead of being lost. Never over this
-- client's own block; checked again (Read, with our guild). Newer only (Family.Newer); an end ({ version, key, at })
-- comes only from an officer, ends only a relayed family of that key, at that version or older, from a block no newer.
function Family:_TakeSite(d, sender, issuer)
    self._siteHeard = clock()
    local db = GuildOS.db
    if type(d) ~= "table" or not db or not GuildOS:StillOnGuildDB() then return false end
    if type(sender) ~= "string" then return false end
    local by = issuer or sender
    if type(by) ~= "string" or by == "" then return false end
    if issuer and d.gone ~= nil then return false end   -- an end is never handed on
    if not GuildOS:IsOfficerByName(by) then
        if d.f ~= nil then self:_Pend(d, sender, issuer) end
        return false
    end
    if self:SiteFamily() ~= nil then return false end
    local held = type(db.familySite) == "table" and db.familySite or nil
    if d.gone ~= nil then
        local g = type(d.gone) == "table" and d.gone or nil
        local v = g and int(g.version, 1, Family.ID_MAX)
        local key = g and type(g.key) == "string" and #g.key == Family.KEY_LEN and g.key or nil
        if not (v and key) then return false end
        -- An officer of a version before ADR-0049 says no hour: the end then covers the copy it ends, and older.
        local gone = { version = v, key = key, at = GuildOS.Finite(g.at) or (held and held.at) }
        if not held or not held.relayed or not Family.Ended(gone, held) then return false end
        db.familySite, db.familyGone, db.familyGoneOwn = nil, gone, nil
        self:_Changed()
        return true
    end
    local fam = Family.Read(d.f, myGuild())
    if not fam then return false end
    fam.at = GuildOS.Finite(d.at)
    local gone = goneOf(db)
    if Family.Ended(gone, fam) then return false end
    if held then
        if held.key ~= fam.key then
            if not Family.Newer(fam, held) then return false end
        else
            if fam.version < held.version then return false end
            if fam.version == held.version and ((fam.at or 0) < (held.at or 0) or sameFamily(fam, held)) then
                if sameFamily(fam, held) and not held.by then held.by = by end
                return false
            end
        end
    end
    if gone and gone.key == fam.key and not db.familyGoneOwn then db.familyGone = nil end
    fam.relayed, fam.by = true, by
    db.familySite = fam
    self:_Changed()
    return true
end

-- A copy whose officer could not be checked: kept for PENDING_TTL seconds, one per officer it names, a few at most.
function Family:_Pend(d, sender, issuer)
    local by = issuer or sender
    self._pending = self._pending or {}
    local list = self._pending
    for i = #list, 1, -1 do
        if list[i].by == by or clock() - list[i].t > Family.PENDING_TTL then table.remove(list, i) end
    end
    if #list >= 5 then table.remove(list, 1) end
    list[#list + 1] = { d = d, sender = sender, issuer = issuer, by = by, t = clock() }
end

-- The roster came in (or changed): the copies waiting for it are checked again. True when one was taken.
function Family:_RetryPending()
    local list = self._pending
    if not list or #list == 0 then return false end
    self._pending = nil
    local took = false
    for _, p in ipairs(list) do
        if clock() - p.t <= Family.PENDING_TTL then
            if GuildOS:IsOfficerByName(p.by) then
                took = self:_TakeSite(p.d, p.sender, p.issuer) or took
            else
                self._pending = self._pending or {}
                table.insert(self._pending, p)
            end
        end
    end
    return took
end

-- A member asked at login with the version and block time it holds: an officer whose own block says otherwise
-- answers after a moment, unless another officer did first.
function Family:_Answer(version, at, key)
    if not (GuildOS.SyncService and GuildOS:IsOfficer() and GuildOS:StillOnGuildDB()) then return end
    local site = self:SiteFamily()
    if site == nil then return end
    version, at = tonumber(version) or 0, tonumber(at) or 0
    if site and site.key == key and site.version == version and (site.at or 0) <= at then return end
    if not site and not (version > 0 and GuildOS.db.familyGoneOwn
                         and Family.Ended(goneOf(GuildOS.db), { key = key, version = version })) then
        return
    end
    -- Compared with the moment of this ask, never reset: a second ask must not re-arm the timers of officers whose
    -- answer to the first was already made unnecessary by somebody else's.
    local asked = clock()
    GuildOS.Compat.After(math.random() * Family.ANSWER_MAX, function()
        if (self._siteHeard or -1) >= asked then return end
        self:PublishSite()
    end)
end

function Family:Ask()
    local t = clock()
    if self._askedAt and t - self._askedAt < Family.ASK_GAP then return end
    if not (GuildOS.SyncService and IsInGuild and IsInGuild() and GuildOS:StillOnGuildDB()) then return end
    self._askedAt = t
    local held = GuildOS.db.familySite
    GuildOS.SyncService:Publish("family", "ask", { version = type(held) == "table" and held.version or 0,
                                                  at = type(held) == "table" and held.at or 0,
                                                  key = type(held) == "table" and held.key or nil })
    if not self._toldSite and GuildOS:IsOfficer() then
        self._toldSite = true
        self:PublishSite()
    end
end

-- Any member holding a copy newer than the asker's hands it on ("have", ADR-0049), after the officers' moment and a
-- random one of its own, unless somebody's copy came first. Only a copy that names its officer (`by`): the receiver
-- checks that officer on its roster. An officer whose own block reads it answers as the site instead (_Answer). An
-- asker holding a newer copy than ours makes us ask, so it hands its copy on.
function Family:_Hand(version, at, key)
    if not (GuildOS.SyncService and GuildOS:StillOnGuildDB()) then return end
    if GuildOS:IsOfficer() and self:SiteFamily() ~= nil then return end
    local held = self:Get()
    local theirs = { key = key, version = tonumber(version) or 0, at = tonumber(at) or 0 }
    if held and key and Family.Newer(theirs, held) then
        self:Ask()
        return
    end
    if not (held and type(held.by) == "string" and Family.Newer(held, theirs)) then return end
    local asked = clock()
    GuildOS.Compat.After(Family.ANSWER_MAX + math.random() * Family.HAVE_MAX, function()
        if (self._siteHeard or -1) >= asked then return end
        local cur = self:Get()
        if not (cur and type(cur.by) == "string") then return end
        GuildOS.SyncService:Publish("family", "have", { f = cur, at = cur.at, by = cur.by })
    end)
end

function Family:OnSync(env, sender)
    local d = env and env.data
    if type(d) ~= "table" or not GuildOS:StillOnGuildDB() then return end
    if env.act == "site" then
        self:_TakeSite(d, sender)
    elseif env.act == "have" then
        if type(d.by) == "string" and d.by ~= "" and d.gone == nil then self:_TakeSite(d, sender, d.by) end
        self._siteHeard = clock()
    elseif env.act == "ask" then
        local key = type(d.key) == "string" and d.key or nil
        self:_Answer(d.version, d.at, key)
        self:_Hand(d.version, d.at, key)
    end
end

-- Pure. The name in the game's "<name> has come online." (`fmt`, ERR_FRIEND_ONLINE_SS: the name may be in it twice, a
-- link and its text), or nil.
function Family.OnlineName(msg, fmt)
    if type(msg) ~= "string" or type(fmt) ~= "string" or not fmt:find("%s", 1, true) then return nil end
    local pat = "^" .. fmt:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%s", "(.-)") .. "$"
    local ok, name = pcall(string.match, msg, pat)
    return ok and type(name) == "string" and name ~= "" and name or nil
end

-- While no family is held: an officer of ours coming online is asked a moment later, once its addon has loaded.
function Family:_OnOnline(msg)
    if self:Active() or not GuildOS.db then return false end
    local name = Family.OnlineName(msg, _G.ERR_FRIEND_ONLINE_SS)
    if not (name and GuildOS:IsOfficerByName(name)) then return false end
    GuildOS.Compat.After(Family.ONLINE_ASK, function()
        if not Family:Active() then GuildOS:SafeCall(Family.Ask, Family) end
    end)
    return true
end

-- The roster came in or changed: copies waiting for it are checked; the first roster of the session, with no family
-- held, asks again (the login's ask may have been answered before anybody read as an officer).
function Family:_OnRoster()
    if not GuildOS.db or (GetNumGuildMembers and GetNumGuildMembers() or 0) == 0 then return end
    self:_RetryPending()
    if not self._rosterSeen then
        self._rosterSeen = true
        if not self:Active() and self._askedAt then
            self._askedAt = nil
            self:Ask()
        end
    end
end

function Family:_Changed()
    self._mineOf, self._chanFor = nil, nil
    self:LeaveStale()
    if self:Active() then self:EnsureJoined() else link().KeepListening("familyPrevJoined", nil) end
    if self.onChange then pcall(self.onChange) end
end

----------------------------------------------------------------------
-- The channel
----------------------------------------------------------------------
function Family:ChannelName()
    local fam = self:Get()
    if not fam then return nil end
    if self._chanFor ~= fam.key then self._chanFor, self._chan = fam.key, Family.ChannelNameFor(fam.key) end
    return self._chan
end

-- The channel's password, derived from the key as the name is (a 32-character password is more than the game was
-- shown to take).
function Family:ChannelPassword()
    local fam = self:Get()
    if not fam then return nil end
    if self._pwFor ~= fam.key then self._pwFor, self._pw = fam.key, Family.ChannelPasswordFor(fam.key) end
    return self._pw
end

-- The channel of the key before the last turn, { name, password }, while it is listened on (specs/156 §4), or nil.
function Family:Prev()
    local fam = self:Get()
    local p = fam and type(fam.prev) == "table" and fam.prev or nil
    if not p or p.key == fam.key or (tonumber(p.till) or 0) <= now() then return nil end
    if self._prevFor ~= p.key then
        self._prevFor = p.key
        self._prevChan = { name = Family.ChannelNameFor(p.key), password = Family.ChannelPasswordFor(p.key) }
    end
    return self._prevChan
end

function Family:IsPrevChannel(chanBaseName)
    local p = type(chanBaseName) == "string" and self:Prev()
    return p ~= nil and p ~= false and #chanBaseName == #p.name and chanBaseName:lower() == p.name:lower()
end

function Family:ChannelIndex()
    local name = self:ChannelName()
    local id = name and GuildOS.Compat.ChannelId(name) or 0
    return id > 0 and id or nil
end

-- The channel's raw lines and notices never print. Lengths first: no string for every General line.
function Family:_Filter(chanBaseName)
    local name = self._chan
    if not name or type(chanBaseName) ~= "string" then return false end
    if #chanBaseName == #name and chanBaseName:lower() == name:lower() and self:ChannelName() == name then return true end
    return self:IsPrevChannel(chanBaseName)   -- the old key's channel, listened on for 48 h
end

local function me()
    return GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName() or "?", GetRealmName())
end

-- The channel this character joined, with which key: per character, as channels are.
function Family:_Joined(set, value)
    local db = GuildOS.db
    db.familyJoined = type(db.familyJoined) == "table" and db.familyJoined or {}
    if set then db.familyJoined[me()] = value end
    return db.familyJoined[me()]
end

-- Leaves the channel this character joined when it is not the one in force: the family ended, or a new key (a
-- branch joined or left). True when it left one.
function Family:LeaveStale()
    if not GuildOS.db then return false end
    local j = self:_Joined()
    if type(j) ~= "table" or type(j.name) ~= "string" then return false end
    -- The game answers no guild for a moment during a reload or a zone change: the channel stays until the guild is
    -- known to have changed, or has stayed unknown for GUILD_SETTLE seconds (the character left it).
    if not myGuild() then
        local t = clock()
        self._guildUnknownSince = self._guildUnknownSince or t
        if t - self._guildUnknownSince < Family.GUILD_SETTLE then return false end
    else
        self._guildUnknownSince = nil
    end
    local fam, name = self:Get(), self:ChannelName()
    if fam and name and j.name:lower() == name:lower() and j.key == fam.key then return false end
    -- The key turned and the old one is still listened on (specs/156 §4): kept, as the channel listened on.
    local prev = fam and self:Prev()
    if prev and j.name:lower() == prev.name:lower() then
        self:_Joined(true, nil)
        link().KeepListening("familyPrevJoined", prev, "family-prev")
        return false
    end
    self:_Joined(true, nil)
    if GuildOS.CancelChannelJoin then GuildOS:CancelChannelJoin(j.name, nil) end   -- a join of it still held for the game's channels (#494)
    GuildOS:NoteHiddenChannel(j.name, false)
    if GuildOS.Compat.ChannelId(j.name) > 0 then
        GuildOS.Compat.LeaveChannel(j.name)
        return true
    end
    return false
end

-- A family channel this character is in and holds no record of (#471), as AllianceLink:LeaveForeign: the game rejoins
-- a character's channels at login, and one that changed guild has the record in its old guild's db. Left once a
-- login: every channel of the family's shape ("GOSF" .. twelve base-36 characters) that is not the one in force.
-- Pure. Whether `name` is exactly a family's channel: "GOSF" and twelve base-36 characters (a-z, 0-9) with a digit
-- among them, as nearly every key's are; a player's own channel ("GOSFriendsofmine") is not. One this character
-- joined is left whatever its shape (GuildOS:HiddenChannels).
function Family.IsChannelShape(name)
    if type(name) ~= "string" or #name ~= 4 + 2 * Family.CHANNEL_HASH_LEN then return false end
    local hash = name:match("^GOSF([a-z0-9]+)$")
    return hash ~= nil and hash:find("%d") ~= nil
end
function Family:LeaveForeign()
    if not GuildOS.db then return 0 end
    local prev = self:Prev()
    local left = GuildOS:LeaveForeignChannels("GOSF", function(n)
        return Family.IsChannelShape(n)
    end, { self:ChannelName(), prev and prev.name })
    local j = self:_Joined()
    if left > 0 and type(j) == "table" and type(j.name) == "string" and GuildOS.Compat.ChannelId(j.name) == 0 then
        self:_Joined(true, nil)
    end
    return left
end

-- Idempotent: the watchdog, the channel list's events and a login come here. A refusal stands until the key
-- changes or the player asks again (/gos family join).
function Family:EnsureJoined()
    if not GuildOS.db then return false end
    self:SyncSite()
    self:LeaveStale()
    link().KeepListening("familyPrevJoined", self:Prev(), "family-prev")
    local fam, name = self:Get(), self:ChannelName()
    if not fam or not name then return false end
    if not self:ChannelIndex() then
        local e = self._joinError
        if e and e.name == name and Family.JOIN_REFUSED[e.reason] then return false end
        local t = clock()
        if self._joinFor == name and self._joinAt and t - self._joinAt < Family.JOIN_GAP then return false end
        self._joinFor, self._joinAt = name, t
        -- After the game's own channels (#494): one held is joined once they are in.
        local _, held = GuildOS:JoinChannelLate(name, self:ChannelPassword(), { owner = "family", own = true })
        if held then return false end
    end
    local ok = self:ChannelIndex() ~= nil
    if ok then
        self._joinAt, self._joinError = nil, nil
        GuildOS.Compat.RemoveChannelFromFrames(name)
        local j = self:_Joined()
        if not (type(j) == "table" and j.name == name and j.key == fam.key) then
            self:_Joined(true, { name = name, key = fam.key })
        end
        GuildOS:NoteHiddenChannel(name, true)
    end
    return ok
end

function Family:Rejoin()
    self._joinError, self._joinAt, self._refusalSaid = nil, nil, nil
    return self:EnsureJoined()
end

function Family:Throttled()
    return self._throttledAt ~= nil and clock() - self._throttledAt < Family.THROTTLE_HOLD
end

-- Read-only, for the Family tab (Modules/FamilyHealth.lua): the channel's refusal in force, { name, reason, t }, or nil.
function Family:JoinError()
    return self._joinError
end

-- The server's notices about our channel: a refusal is kept (and said once), "throttled" holds the sending.
function Family:_OnNotice(notice, channel)
    local name = self:ChannelName()
    if not name or type(notice) ~= "string" or type(channel) ~= "string" then return end
    local base = channel:match("^%d+%.%s*(.+)$") or channel
    if base:lower() ~= name:lower() then return end
    -- Anything but a join, a change or a leave refuses what we send: our timer sends wait (#466).
    if notice == "THROTTLED" or not Family.NOTICE_OK[notice] then GuildOS.Compat.HoldChannel(name, clock()) end
    if notice == "THROTTLED" then
        self._throttledAt = clock()
        self:_Throttle()
        return
    end
    if notice == "YOU_JOINED" or notice == "YOU_CHANGED" or notice == "SUSPENDED" then self._joinError = nil return end
    if notice == "YOU_LEFT" then return end
    self:_Refuse(name, notice)
end

function Family:_Refuse(name, reason)
    self._joinError = { name = name, reason = reason, t = now() }
    self._refusalSaid = self._refusalSaid or {}
    if Family.JOIN_REFUSED[reason] and not self._refusalSaid[reason] then
        self._refusalSaid[reason] = true
        GuildOS:Print("|cffFF9900" .. (reason == "TOO_MANY_CHANNELS"
            and L["The family channel could not be joined: this character is in too many channels. Leave one and type /gos family join."]
            or L["The family channel refused this character. Type /gos family join to try again; if it stays, send /gos family status to the maintainer."]) .. "|r")
    end
end

-- A "too many channels" refusal holds while the character is in CHANNEL_CAP channels: once one is left (the channel
-- list's update says so) it is lifted and the join tried again, with no /gos family join.
function Family:_FreeSlot()
    local e = self._joinError
    if not (e and e.reason == "TOO_MANY_CHANNELS") then return false end
    if #GuildOS.Compat.JoinedChannels() >= Family.CHANNEL_CAP then return false end
    self._joinError, self._joinAt = nil, nil
    if self._refusalSaid then self._refusalSaid.TOO_MANY_CHANNELS = nil end
    return true
end

function Family:_OnSystem(msg)
    -- "Too fast" answering one of our own timer sends on the family's channel: its timer sends wait (#466).
    local own, ours = GuildOS.Compat.OwnChannelThrottle(msg), self:ChannelName()
    if own and ours and own:lower() == ours:lower() then GuildOS.Compat.HoldChannel(own) end
    if type(_G.ERR_CHAT_THROTTLED) == "string" and msg == _G.ERR_CHAT_THROTTLED then
        if self:ChannelIndex() then self._throttledAt = clock() end
        return
    end
    local text = _G.ERR_TOO_MANY_CHAT_CHANNELS
    if type(text) ~= "string" or msg ~= text then return end
    local name = self:ChannelName()
    if name and not self:ChannelIndex() and self._joinFor == name then self:_Refuse(name, "TOO_MANY_CHANNELS") end
end

----------------------------------------------------------------------
-- The shared /g
----------------------------------------------------------------------
-- The player's switch: the family's /g shown in ours (on by default). Our own /g goes to the family either way:
-- the leadership's decision, not each reader's.
-- Since #618 the family's chat has a route per character (AllianceChat:Route "family"): hidden is "off", shown is
-- with /g or the window the player sent it to.
function Family:Bridge()
    local chat = GuildOS.AllianceChat
    if chat and chat.Route then return chat:Route("family") ~= "off" end
    local db = GuildOS.db
    return not (db and db.familyPrefs and db.familyPrefs.bridge == false)
end

function Family:SetBridge(on)
    local db = GuildOS.db
    if not db then return end
    db.familyPrefs = type(db.familyPrefs) == "table" and db.familyPrefs or {}
    db.familyPrefs.bridge = on and true or false
    local chat = GuildOS.AllianceChat
    if chat and chat.SetRoute then
        local cur = chat:Route("family")
        if not on then chat:SetRoute("family", "off") elseif cur == "off" then chat:SetRoute("family", "guild") end
    end
end

-- Pure on its state. Whether the /g line `text` of `who` was drawn from the OTHER channel (`src` "fam" or "ally")
-- less than DUP_WINDOW seconds ago; else it is recorded as drawn from `src`. A guild in an alliance and a family
-- hears a family guild's line on both channels: the second copy is not drawn, whichever comes first, and nothing is
-- skipped only for its guild.
-- The two copies may read apart by a link's colour or the language filter (ChatRelay.FindLine, #729).
Family.drawn, Family.drawnN = {}, 0
function Family.Seen(src, who, text, t)
    local R = GuildOS.ChatRelay
    local key = tostring(who):lower()
    local line = R and R.LineText(text) or tostring(text)
    local list = Family.drawn[key]
    if not list then
        if Family.drawnN >= Family.DUP_MAX then Family.drawn, Family.drawnN = {}, 0 end
        Family.drawnN = Family.drawnN + 1
        list = {}
        Family.drawn[key] = list
    end
    for i = #list, 1, -1 do
        if t - list[i].t > Family.DUP_WINDOW then table.remove(list, i) end
    end
    local e
    if R then
        e = R.FindLine(list, line)
    else
        for _, one in ipairs(list) do
            if one.text == line then e = one break end
        end
    end
    if e and e.src ~= src then return true end
    if not e then
        e = { text = line }
        list[#list + 1] = e
    end
    e.src, e.t = src, t
    return false
end

-- A line of /g the player just sent, inside the key press that sent it (AllianceLink:OnPlayerChat, which hands the
-- family its turn first and the alliance what is left of `budget`).
function Family:OnPlayerChat(chatType, text, budget)
    if chatType == "GUILD" then self:Say(text, budget) end
end

-- `budget` ({ left }): the channel lines this key press may still carry, shared with the alliance's channel; nil,
-- what one press carries (AllianceLink.PartsPerPress).
function Family:Say(text, budget)
    local Link = link()
    local mine = self:Mine()
    local index = mine and self:ChannelIndex()
    if not index then return false end
    local most = budget and budget.left or Link.PartsPerPress()
    if self:Throttled() or self:OnePerPress() then most = math.min(most, 1) end
    local ok, used = false, 0
    self._sendN = (self._sendN or 0) + 1
    local send = self._sendN
    for i, part in ipairs(Link.Split("G", Link.Code(mine), text, mine)) do
        if used >= most then
            self.stats.unsent = self.stats.unsent + 1
            self:_Drop("unsent")
        elseif GuildOS.Compat.InChatLockdown and GuildOS.Compat.InChatLockdown() then
            used = used + 1
            self.stats.unsent = self.stats.unsent + 1
            self:_Drop("lockdown")   -- the game's own /g still went
        else
            used = used + 1
            if GuildOS.Compat.SendChannelMessage(part, index) then
                ok = true
                self.stats.sent = self.stats.sent + 1
                self:_Await(part, i, send)
            else
                self.stats.unsent = self.stats.unsent + 1
                self:_Drop("unsent")
            end
        end
    end
    if budget then budget.left = math.max(0, budget.left - used) end
    return ok
end

----------------------------------------------------------------------
-- What became of the shared /g: drops by reason, and our own parts' echo
----------------------------------------------------------------------
function Family:_Drop(reason)
    local d = self.stats.drop
    d[reason] = (d[reason] or 0) + 1
end

-- The player's /g goes in one channel line a key press: set by hand, or by the echo (a second part that never came
-- back while the first did means the server takes one line a press on this client).
function Family:OnePerPress()
    local db = GuildOS.db
    return db and type(db.familyPrefs) == "table" and db.familyPrefs.onePerPress == true or false
end

function Family:_SetOnePerPress(on)
    local db = GuildOS.db
    if not db then return end
    db.familyPrefs = type(db.familyPrefs) == "table" and db.familyPrefs or {}
    db.familyPrefs.onePerPress = on and true or nil
end

-- A part sent: it waits ECHO_WAIT seconds for the channel to give it back to us.
function Family:_Await(part, i, send)
    local P = Family.pending
    if #P >= Family.ECHO_MAX then table.remove(P, 1) end
    P[#P + 1] = { text = part, i = i, send = send, t = clock() }
    self.stats.echo.sent = self.stats.echo.sent + 1
    GuildOS.Compat.After(Family.ECHO_WAIT + 0.5, function() GuildOS:SafeCall(Family._Expire, Family) end)
end

-- Our own line came back from the channel: the part it is reached the others.
function Family:_Echo(msg)
    local P = Family.pending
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

-- The server said "throttled": the part sent last and not echoed is the one it dropped.
function Family:_Throttle()
    local P, t = Family.pending, clock()
    for k = #P, 1, -1 do
        if t - P[k].t <= 2 then
            table.remove(P, k)
            self:_Drop("throttled")
            return true
        end
    end
    return false
end

-- Parts past ECHO_WAIT with no echo read lost. A second part lost after its first came back: this client's key press
-- carries one channel line, so the next /g goes in one (said once).
function Family:_Expire(at)
    local P, t = Family.pending, at or clock()
    local k = 1
    while k <= #P do
        local e = P[k]
        if t - e.t >= Family.ECHO_WAIT then
            table.remove(P, k)
            self.stats.echo.lost = self.stats.echo.lost + 1
            if e.i >= 2 and self._echoed and (self._echoed[e.send] or 0) >= 1 and not self:OnePerPress() then
                self:_SetOnePerPress(true)
                GuildOS:Print("|cffFF9900" .. L["The second part of a long /g did not reach the family: from now on each /g goes to the family in one line."] .. "|r")
            end
        else
            k = k + 1
        end
    end
end

-- The last /g heard from each family guild, kept across sessions (db.familyLast, one entry a guild of the family).
function Family:_Heard(guild, who, t)
    Family.last[guild] = { t = t, who = who }
    local db = GuildOS.db
    if not db then return end
    local store = type(db.familyLast) == "table" and db.familyLast or {}
    db.familyLast = store
    store[guild] = { t = t, who = who }
    local fam = self:Get()
    if fam then
        for g in pairs(store) do
            if not Family.GuildOf(fam, g) then store[g] = nil end
        end
    end
end

function Family:LastHeard(guild)
    local db = GuildOS.db
    local e = db and type(db.familyLast) == "table" and db.familyLast[guild] or nil
    if type(e) == "table" and tonumber(e.t) and type(e.who) == "string" then return e end
    return Family.last[guild]
end

-- Who of each family guild is on the channel with Guild OS (heard this session), against who of OUR guild is online
-- (the roster): { { guild, mine, onChannel, online, missing = { names } } }. The other guilds' online members are not
-- known here: only who of them the channel heard.
function Family:Coverage(roster)
    local fam = self:Get()
    if not fam then return {} end
    local on = {}
    for who, h in pairs(Family.heard) do
        on[h.g] = on[h.g] or {}
        on[h.g][who] = true
    end
    local myName = link().Speaker(GuildOS.Compat.PlayerName() or "")
    local out = {}
    for _, g in ipairs(fam.guilds) do
        local set = on[g.name] or {}
        local row = { guild = g.name, mine = g.name == self._mineEntry or nil, onChannel = 0 }
        if row.mine and self:ChannelIndex() and myName ~= "" then set[myName] = true end
        for _ in pairs(set) do row.onChannel = row.onChannel + 1 end
        if row.mine and type(roster) == "table" then
            row.online, row.missing = 0, {}
            for _, name in ipairs(roster) do
                row.online = row.online + 1
                if not set[name] then row.missing[#row.missing + 1] = name end
            end
            table.sort(row.missing)
        end
        out[#out + 1] = row
    end
    return out
end

-- Our guild's members online now, short names (the roster as the game holds it).
function Family:OnlineRoster()
    local out = {}
    if not (GetNumGuildMembers and GetGuildRosterInfo) then return out end
    local n = GetNumGuildMembers() or 0
    for i = 1, n do
        local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
        if online and type(name) == "string" and not GuildOS.Compat.IsSecret(name) then
            out[#out + 1] = link().Speaker(name)
        end
    end
    return out
end

-- Pure: the version a "hi" carries ("v:2.16.15", 2.16.15+), or nil. Older clients put none and skip the field.
function Family.HiVersion(fields)
    for i = 2, #(fields or {}) do
        local v = type(fields[i]) == "string" and fields[i]:match("^v:([%d][%w%.%-]*)$")
        if v and #v <= 24 then return v end
    end
    return nil
end

-- Pure: whether dotted version `a` is older than `b` (the numbers in order; a missing one is 0).
function Family.Older(a, b)
    local pa, pb = {}, {}
    for n in tostring(a):gmatch("%d+") do pa[#pa + 1] = tonumber(n) end
    for n in tostring(b):gmatch("%d+") do pb[#pb + 1] = tonumber(n) end
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x ~= y then return x < y end
    end
    return false
end

-- Members heard on a version older than OLD_VERSION, or that said no version (older than 2.16.15): { { who, guild, v } }.
function Family:Outdated()
    local out = {}
    for who, h in pairs(Family.heard) do
        local e = Family.versions[who]
        local v = e and e.v or nil
        if not v or Family.Older(v, Family.OLD_VERSION) then
            out[#out + 1] = { who = who, guild = h.g, v = v }
        end
    end
    table.sort(out, function(a, b) return a.who < b.who end)
    return out
end

-- The guild a family line came from, or nil: never ours (the game already drew our /g).
function Family:LineGuild(code, said)
    local fam = self:Get()
    local guild = fam and Family.GuildOfLine(fam, code, said)
    if not guild or guild == self._mineEntry then return nil end
    return guild
end

-- `relayed`: a guildmate of the speaker carried the line (Modules/ChatRelay.lua), already counted there.
function Family:_OnChannel(msg, author, lang, _, target, flags, _, _, chanBaseName, _, lineID, guid, relayed)
    if not self:_Filter(chanBaseName) then return end
    if GuildOS.Compat.IsSecret(msg, author) or type(msg) ~= "string" or type(author) ~= "string" then return end
    local Link = link()
    if Link.IsMe(author) then
        self:_Echo(msg)   -- our own /g back from the channel: it reached the others
        return
    end
    local job = Family.LineJob(msg)
    if job then return self:_OnAddon(job, author, true) end
    self.stats.heard = self.stats.heard + 1
    local kind, code, text, said = Link.Decode(msg)
    -- Carried by its speaker: nobody carries it again, and a relay of it already drawn is not drawn twice (ChatRelay).
    local R = GuildOS.ChatRelay
    if kind == "G" and R and not relayed and not R:Arrived("fam", Link.Speaker(author), text, "author") then
        self:_Drop("duplicate")
        Link.AskClass(Link.Speaker(author), guid)   -- the relay had no GUID: this copy names the class (#770)
        return
    end
    local guild = kind == "G" and self:LineGuild(code, said)
    if not guild then
        self.stats.dropped = self.stats.dropped + 1
        self:_Drop("code")
        return
    end
    local who = Link.Speaker(author)
    self:_Heard(guild, who, now())
    if GuildOS.Compat.IsIgnored(author) then
        self:_Drop("ignored")
        return
    end
    if not self:Bridge() then
        self.stats.withheld = self.stats.withheld + 1
        self:_Drop("hidden")
        return
    end
    if Family.Seen("fam", who, text, clock()) then
        self.stats.twice = (self.stats.twice or 0) + 1   -- drawn from the alliance's channel a moment ago
        self:_Drop("duplicate")
        Link.AskClass(who, guid)
        return
    end
    Link.WithClass(who, guild, guid, function(class)
        self:_DrawLine(guild, who, author, text, class, lang, target, flags, lineID, guid)
    end)
end

-- A line of the family's /g drawn, `class` the speaker's when known (Link.WithClass).
function Family:_DrawLine(guild, who, author, text, class, lang, target, flags, lineID, guid)
    local Link = link()
    -- Where the player reads /g (#540). None of the chat windows shows /g: the line is undrawn, said once.
    local drawn = Link.DrawGuildLine(guild, author, text, class, lang, target, flags, lineID, guid, "family")
    if (tonumber(drawn) or 0) > 0 then
        self.stats.shown = self.stats.shown + 1
    else
        self:_Drop("undrawn")
        if not self._undrawnSaid then
            self._undrawnSaid = true
            GuildOS:Print("|cffFF9900" .. L["A family /g line could not be shown: no chat window here shows guild chat. Turn on Guild in a chat window's settings."] .. "|r")
        end
    end
    if GuildOS.GuildChat and GuildOS.GuildChat.AddAllied then
        GuildOS.GuildChat:AddAllied(guild, { n = who, m = text, c = class })
    end
end

-- Somebody came to the channel: their class asked before they say a word, and everybody's said again for them (#770).
function Family:_OnJoin(author, guid)
    local Link = link()
    if type(author) ~= "string" or author == "" or Link.IsMe(author) then return end
    Link.AskClass(Link.Speaker(author), guid)
    if GuildOS.ChatRelay then GuildOS.ChatRelay:Joined("fam") end
end

-- Somebody left the channel: not online for the family any more.
function Family:_OnLeave(author)
    local who = link().Speaker(author)
    if Family.heard[who] then
        Family.heard[who] = nil
        Family.heardN = Family.heardN - 1
    end
end

----------------------------------------------------------------------
-- Other kinds: addon messages on the channel
----------------------------------------------------------------------
-- `fn(sender, guild, rank, fields, gi)` for each message of `kind` from another client of the family. `guild` and
-- `rank` are Family:Sender's: ours checked against our roster, another guild's as claimed.
function Family:OnMessage(kind, fn)
    if type(kind) == "string" and type(fn) == "function" then self.handlers[kind] = fn end
end

-- (family, our guild's name in it, the channel's index, its name) when a message may go on the channel now, else nil
-- and why: "channel" (not in it), "throttled" (the server said too fast), "lockdown" (the game holds chat now),
-- "addon" (this client's channel takes no addon message: WoW: Forever, Compat.ChannelAddonOK) or "held" (a refusal
-- holds the timer sends, Compat.ChannelHeld). What Family:Send checks, asked before too by what must say honestly
-- whether it went (Family:Forward).
function Family:_SendReady()
    local fam, mine = self:Get(), self:Mine()
    local index = mine and self:ChannelIndex()
    if not index then return nil, "channel" end
    if self:Throttled() then return nil, "throttled" end
    local Compat = GuildOS.Compat
    if Compat.InChatLockdown and Compat.InChatLockdown() then return nil, "lockdown" end
    local name = self:ChannelName()
    if not Compat.ChannelAddonOK() then return nil, "addon" end
    if Compat.ChannelHeld(name) then return nil, "held" end
    return fam, mine, index, name
end

-- Says a message of `kind` on the channel (an addon message: it may go from a timer). Whether it went. Never on
-- WoW: Forever unless the channel probe (by itself once a build, Probe:AutoChannel) measured it working (Compat.ChannelAddonOK), nor while a refusal of
-- the channel holds it (Compat.ChannelHeld, #466). `prio`: BULK by default, a message the next tick says again and
-- that is never retried; a one-shot job ("inv", "took") goes NORMAL, retried after a channel throttle.
function Family:Send(kind, fields, prio)
    local fam, mine, index, name = self:_SendReady()
    if not fam then return false end
    local Compat = GuildOS.Compat
    local _, gi = Family.GuildOf(fam, mine)
    local _, _, rank = GetGuildInfo("player")
    GuildOS.Compat.SendAddonMessage(Family.PREFIX, Family.EncodeMsg(kind, fam.version, gi, rank, fields),
                                    "CHANNEL", index, prio or "BULK", nil, function() Compat.NoteChannelSend(name) end)
    self.stats.msgs = self.stats.msgs + 1
    return true
end

-- A job said as a line of the channel from a key press (Family:SayJob), where the channel takes no addon message:
-- only "fwd", then held to the same checks as the addon message.
function Family:SayJob(kind, fields)
    local fam, mine = self:Get(), self:Mine()
    local index = mine and self:ChannelIndex()
    if not (fam and index) then return false end
    local _, gi = Family.GuildOf(fam, mine)
    local _, _, rank = GetGuildInfo("player")
    if not GuildOS.Compat.SendChannelMessage(Family.JobLine(Family.EncodeMsg(kind, fam.version, gi, rank, fields)), index) then
        return false
    end
    self.stats.msgs = self.stats.msgs + 1
    return true
end

-- `line`: the message came as a line of the channel (Family.LineJob), where only "fwd" is taken.
function Family:_OnAddon(text, sender, line)
    if type(sender) ~= "string" or link().IsMe(sender) then return end
    local fam = self:Get()
    local kind, version, gi, rank, fields = Family.DecodeMsg(text)
    if not fam or not kind or version ~= fam.version or (line and not Family.LINE_KINDS[kind]) then
        self.stats.msgDropped = self.stats.msgDropped + 1
        return
    end
    -- One message of a kind from one sender every SENDER_GAP: nobody honest sends them closer.
    self._gap = self._gap or {}
    local slot, t = kind .. "\0" .. sender, clock()
    if self._gap[slot] and t - self._gap[slot] < Family.SENDER_GAP then return end
    self._gapN = (self._gapN or 0) + 1
    if self._gapN > Family.HEARD_MAX then self._gap, self._gapN = {}, 1 end
    self._gap[slot] = t
    local guild, r = self:Sender(sender, gi, rank)
    if not guild then
        self.stats.msgDropped = self.stats.msgDropped + 1
        return
    end
    local who = link().Speaker(sender)
    local fresh = not Family.heard[who]
    if fresh then
        if Family.heardN >= Family.HEARD_MAX then Family.heard, Family.heardN = {}, 0 end
        Family.heardN = Family.heardN + 1
    end
    Family.heard[who] = { g = guild, r = r, t = t }
    local fn = self.handlers[kind]
    if fn then GuildOS:SafeCall(fn, sender, guild, r, fields, gi) end
    -- A hello from one of ours: an officer of our guild has said it, so ours need not (the reply below).
    if kind == "hi" and guild == self._mineEntry and GuildOS:IsOfficerByName(sender) then self._ourHiAt = t end
    -- Somebody new said hello: an officer answers with ours, so who joined earlier is known to them (the officers a
    -- full main's officer is told to ask). Only officers, after a random 0..HI_REPLY_MAX seconds, and not when
    -- another officer of our guild said hello meanwhile; at most once a HI_REPLY_GAP. Members never answer: one
    -- newcomer is a few hellos on the channel, not one from every client.
    if kind == "hi" and fresh and guild ~= self._mineEntry and self._hiSaid and GuildOS:IsOfficer()
       and t - (self._hiReplyAt or -math.huge) >= Family.HI_REPLY_GAP then
        self._hiReplyAt = t
        GuildOS.Compat.After(math.random() * Family.HI_REPLY_MAX, function()
            if (self._ourHiAt or -math.huge) >= t then return end
            GuildOS:SafeCall(Family.SayHi, Family, true)
        end)
    end
end

-- The family's officers of `guild` heard on the channel this session (and not gone from it), short names, at most
-- `max`.
function Family:OfficersHeard(guild, max)
    local out = {}
    for who, h in pairs(Family.heard) do
        if h.g == guild and self:IsOfficer(guild, h.r) then out[#out + 1] = who end
    end
    table.sort(out)
    for i = #out, (max or 5) + 1, -1 do out[i] = nil end
    return out
end

----------------------------------------------------------------------
-- "hi": once a session. The rank (in the envelope), the main officers' threshold (a main's officer only), and the
-- account's characters in the family: "<key>@<guild index>".
----------------------------------------------------------------------
-- This account's characters in the family's guilds (GuildOSDB.accountChars, AltAutoDetect's registry): { [key] =
-- guild name of the list }.
function Family:OwnChars()
    local fam = self:Get()
    local out = {}
    local chars = type(GuildOSDB) == "table" and type(GuildOSDB.accountChars) == "table" and GuildOSDB.accountChars or {}
    for key, info in pairs(fam and chars or {}) do
        local g = type(info) == "table" and type(info.guild) == "string" and Family.GuildOf(fam, info.guild)
        if g and type(key) == "string" then out[GuildOS:LocalMemberKey(key)] = g.name end
    end
    return out
end

-- The player's switch (Settings › Privacy), the account's: whether "hi" names this account's characters in the family.
-- OFF by default: every member of every guild of the family who runs Guild OS reads it.
function Family:SharesChars()
    return type(GuildOSDB) == "table" and GuildOSDB.familyShareChars == true
end

function Family:SetSharesChars(on)
    if type(GuildOSDB) == "table" then GuildOSDB.familyShareChars = on and true or nil end
end

-- The characters "hi" may name: this account's in the family (OwnChars), never one the player said no to in the
-- alt prompt (AltAutoDetect, a pair answered "no", with this character or any other), and only with the switch on.
-- { [key] = guild name }, empty when nothing may go.
function Family:SharedChars()
    if not self:SharesChars() then return {} end
    local own = self:OwnChars()
    local AD = GuildOS.AltAutoDetect
    local asks = AD and AD._Asks and AD:_Asks() or {}
    local mine = GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName(), GuildOS:RealmName())
    for pk, p in pairs(asks) do
        if type(p) == "table" and p.d == "no" and type(pk) == "string" then
            local x, y = pk:match("^(.-)|(.+)$")
            -- Said no with this character: the other is not named; between two others: neither.
            if x == mine then own[y] = nil elseif y == mine then own[x] = nil elseif x then own[x], own[y] = nil, nil end
        end
    end
    return own
end

function Family:SayHi(again)
    local fam = self:Get()
    if not fam or (self._hiSaid and not again) or not self:ChannelIndex() then return false end
    local fields = { (self:IsMain() and GuildOS:IsOfficer()) and tostring(self:MainOfficerMax()) or "-" }
    -- The version, second (2.16.15+): an older client reads fields 2.. as "key@index" and skips this one.
    local ver = type(GuildOS.VERSION) == "string" and GuildOS.VERSION:match("^[%d][%w%.%-]*$")
    if ver and #ver <= 24 then fields[#fields + 1] = "v:" .. ver end
    local own, keys = self:SharedChars(), {}
    local mine = GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName(), GuildOS:RealmName())
    for key in pairs(own) do keys[#keys + 1] = key end
    table.sort(keys)
    if #keys >= 2 and own[mine] then
        for i = 1, math.min(#keys, Family.ALT_MAX) do
            local _, gi = Family.GuildOf(fam, own[keys[i]])
            fields[#fields + 1] = keys[i]:gsub("[@%c]", "") .. "@" .. gi
        end
    end
    if self:Send("hi", fields) then self._hiSaid = true end
    return self._hiSaid == true
end

-- Pure on its arguments: the account a "hi" names, { [key] = guild name }, only when the sender is one of them.
function Family.ReadAccount(fam, senderKey, fields)
    local out, has = {}, false
    for i = 2, math.min(#(fields or {}), Family.ALT_MAX + 2) do   -- + the version (2.16.15+)
        local key, gi = tostring(fields[i]):match("^([^@]+)@(%d)$")
        local g = key and fam.guilds[tonumber(gi)]
        if g and #key <= 96 then
            key = GuildOS:LocalMemberKey(key)
            out[key] = g.name
            if key == senderKey then has = true end
        end
    end
    return has and out or nil
end

function Family:_OnHi(sender, guild, _, fields)
    local fam = self:Get()
    local db = GuildOS.db
    local v = Family.HiVersion(fields)
    if v then
        local who = link().Speaker(sender)
        if not Family.versions[who] then
            if Family.versionsN >= Family.HEARD_MAX then Family.versions, Family.versionsN = {}, 0 end
            Family.versionsN = Family.versionsN + 1
        end
        Family.versions[who] = { v = v, g = guild, t = now() }
    end
    -- fields[1], the main officers' threshold a main's officer says, is read by nobody (MainOfficerMax): kept on the
    -- wire for the site's data or a check that can vouch for it.
    db.familyMainMax = nil
    local key = GuildOS:SenderKey(sender)
    local account = key and Family.ReadAccount(fam, key, fields)
    if account then
        db.familyAlts = type(db.familyAlts) == "table" and db.familyAlts or {}
        local store = db.familyAlts
        if not store[key] then
            local n = 0
            for k, e in pairs(store) do
                n = n + 1
                if type(e) ~= "table" or now() - (tonumber(e.t) or 0) > Family.ALT_TTL then store[k] = nil end
            end
            if n >= Family.ALT_KEEP then return end
        end
        store[key] = { t = now(), k = account }
        self._altsRev = (self._altsRev or 0) + 1
    end
end

-- Whether two member keys are one person: both on this account, or each one's client named the other ("hi": a
-- claim counts only when both characters made it, so nobody can attach themselves to somebody else).
function Family:SamePerson(a, b)
    if type(a) ~= "string" or type(b) ~= "string" or a == b then return a == b end
    local own = self:OwnChars()
    if own[a] and own[b] then return true end
    local store = GuildOS.db and GuildOS.db.familyAlts
    local ea, eb = type(store) == "table" and store[a], type(store) == "table" and store[b]
    return type(ea) == "table" and type(eb) == "table" and type(ea.k) == "table" and type(eb.k) == "table"
        and ea.k[b] ~= nil and eb.k[a] ~= nil
end

-- The characters of `key`'s person in the OTHER guilds of the family: { { key, guild } }, by key.
function Family:AltsOf(key)
    local out = {}
    if not self:Active() or type(key) ~= "string" then return out end
    local own = self:OwnChars()
    local cand = {}
    if own[key] then
        for k, g in pairs(own) do cand[k] = g end
    end
    local store = GuildOS.db.familyAlts
    local mine = type(store) == "table" and store[key]
    if type(mine) == "table" and type(mine.k) == "table" then
        for k, g in pairs(mine.k) do cand[k] = cand[k] or g end
    end
    for k, g in pairs(cand) do
        if k ~= key and g ~= self._mineEntry and self:SamePerson(key, k) then out[#out + 1] = { key = k, guild = g } end
    end
    table.sort(out, function(x, y) return x.key < y.key end)
    return out
end

-- For the member's card: "In the family: Bob (Netos da Horda)", or nil.
function Family:AltsLine(key)
    local list = self:AltsOf(key)
    if #list == 0 then return nil end
    local parts = {}
    for i, a in ipairs(list) do parts[i] = (a.key:match("^([^-]+)") or a.key) .. " (" .. a.guild .. ")" end
    return string.format(L["In the family: %s"], table.concat(parts, ", "))
end

----------------------------------------------------------------------
-- For the screens (UI/RosterFrame.lua's members tile)
----------------------------------------------------------------------
-- "Family: Filhos da Horda · Netos da Horda", or nil with no family.
function Family:BadgeText()
    local fam = self:Get()
    if not fam then return nil end
    local names = {}
    for i, g in ipairs(fam.guilds) do names[i] = g.name end
    return string.format(L["Family: %s"], table.concat(names, " \194\183 "))
end

-- One line a guild: its name, members of its cap, main / us / takes newcomers; and the recruiting line while the
-- main is full. Nil with no family.
function Family:BadgeLines()
    local fam = self:Get()
    if not fam then return nil end
    local out = {}
    for _, g in ipairs(fam.guilds) do
        local tags = {}
        if g.main then tags[#tags + 1] = L["main"] end
        if g.name == self._mineEntry then tags[#tags + 1] = L["us"] end
        if g.recruits then tags[#tags + 1] = L["takes newcomers"] end
        local count = g.members and (g.cap and string.format("%d/%d", g.members, g.cap) or tostring(g.members)) or nil
        out[#out + 1] = g.name .. (count and (" \194\183 " .. count) or "")
            .. (#tags > 0 and (" (" .. table.concat(tags, ", ") .. ")") or "")
    end
    local to, main = Family.Recruit(fam)
    if to then out[#out + 1] = string.format(L["%s is full: newcomers go to %s."], main, to) end
    return out
end

----------------------------------------------------------------------
-- Recruiting into the branch while the main is full
----------------------------------------------------------------------
-- A keyword whisper reached a full main's officer (Recruitment:_HandleKeywordWhisper): the newcomer is told, the
-- branch's officers get the job, and this officer whom to ask. Whether it was handed off.
function Family:HandOff(sender, author)
    local branch, main = self:Redirect()
    if not branch or type(sender) ~= "string" or sender == "" then return false end
    local reply = string.format(L["%s is full. You will be invited to %s, the family's other guild."], main, branch)
    local Q = GuildOS.WhisperQueue
    if Q and Q.Push then Q:Push(author or sender, reply, "high") else GuildOS.Compat.SendWhisper(reply, author or sender) end
    -- The whole name, realm and all (a cross-realm whisper's), as the branch's officer must type it.
    local full = Family.InviteName(author) or Family.InviteName(sender)
    local sent = full and self:Send("inv", { full }, "NORMAL") or false
    local officers = self:OfficersHeard(branch, 3)
    if not sent then
        GuildOS:Print(string.format(L["%s is full: %s goes to %s. Ask an officer of %s to invite them."], main, sender,
            branch, branch))
    elseif #officers > 0 then
        GuildOS:Print(string.format(L["%s is full: %s goes to %s. Ask %s to invite them."], main, sender, branch,
            table.concat(officers, ", ")))
    else
        GuildOS:Print(string.format(L["%s is full: %s goes to %s. No officer of %s is on: ask one to invite them."],
            main, sender, branch, branch))
    end
    return true, sent
end

-- Pure. A name a job may carry: a character's shape, letters (any script) and, on WoW: Forever, a surname after a
-- space or a hyphen, then an optional "-Realm" (letters, digits, an apostrophe); never a bar, a control character or
-- anything else. The name, or nil.
function Family.InviteName(v)
    if type(v) ~= "string" or v == "" or #v > 96 or v:find("[|%c]") then return nil end
    local first, rest = v:match("^([%a\128-\255]+)(.*)$")
    if not first or #first > 48 then return nil end
    local sur, after = rest:match("^ ([%a\128-\255]+)(.*)$")
    if sur then rest = after end
    if rest == "" then return v end
    if rest:match("^%-[%a%d\128-\255']+$") or rest:match("^%-[%a\128-\255]+%-[%a%d\128-\255']+$") then return v end
    return nil
end

-- Whether a job's sender is an officer of the main this client can vouch for: on our own roster at an officer's rank
-- when we are the main. A branch cannot see the main's roster and the site sends no officers, so there it is never
-- vouched: the job is shown as that member's request, accepted with a click.
function Family:KnownMainOfficer(sender)
    if not self:IsMain() then return false end
    local key = GuildOS:SenderKey(sender)
    local r = key and self:_RosterRanks()[key]
    return r ~= nil and self:IsOfficer(self._mineEntry, r)
end

-- The job on an officer's client of the guild it is for. Two kinds share it:
--   * "inv", the automatic hand-off (Family:HandOff): only to the branch that takes newcomers now, from somebody of the
--     full main whose rank (their word) is an officer's. No rank test (#449 review): on a branch the main's officer
--     threshold is not known (only 1 is assumed), and the claim is anybody's word anyway.
--   * "fwd", an officer's manual hand-off (Family:Forward): to the guild the job names, main or branch, whether the main
--     is full or not, and only from a sender Family:IsOfficerByName calls an officer of the family (our roster's rank
--     for one of ours, the main's rule through `ranks` for another guild's claim). Never from our own guild: an
--     officer of ours invites by themselves. A kind of its own, so a client that knows only "inv" never reads a job
--     meant for another guild as one for the branch that takes newcomers; it drops "fwd" as an unknown kind.
-- Either way a name of a character's shape, and only where this character may invite and the auto-invite is on
-- (Recruitment:FamilyInvite: its filters and the bans, the guild's own and the alliance's, never without this
-- officer's key press or click). The first officer who takes it tells the others ("took").
function Family:_OnInvite(sender, guild, rank, fields, gi, forward)
    local fam = self:Get()
    local name = Family.InviteName(fields and fields[1])
    if not fam or not name then return end
    local asker = link().Speaker(sender)
    local from
    if forward then
        local target = fam.guilds[tonumber(fields[2]) or 0]
        if not target or target.name ~= self._mineEntry or guild == self._mineEntry then return end
        if not self:ForwardFromOfficer(sender, gi, rank, fields[3]) then return end
        -- The same job comes twice, as an addon message and as a line (Family:Forward): taken once.
        local t, slot = clock(), link().Speaker(sender) .. "\0" .. name:lower()
        self._fwdSeen = self._fwdSeen or {}
        if self._fwdSeen[slot] and t - self._fwdSeen[slot] < Family.FWD_SAME then return end
        self._fwdSeenN = (self._fwdSeenN or 0) + 1
        if self._fwdSeenN > Family.HEARD_MAX then self._fwdSeen, self._fwdSeenN = {}, 1 end
        self._fwdSeen[slot] = t
        from = guild
        asker = asker .. " (" .. guild .. ")"
    else
        local branch, main = Family.Recruit(fam)
        if not branch or branch ~= self._mineEntry or guild ~= main then return end
        from = main
        if self:KnownMainOfficer(sender) then asker = asker .. " (" .. main .. ")" end
    end
    if not (CanGuildInvite and CanGuildInvite()) then return end
    local R = GuildOS.Recruitment
    if not (R and R.FamilyInvite) then return end
    R:FamilyInvite(GuildOS:SenderName(name) or name, from, asker, function() Family:Send("took", { name }, "NORMAL") end,
        forward)
end

-- Another officer of ours took a job: off this client's queue. Only from our own roster (Family:Sender) at an
-- officer's rank by our guild's own rule (GuildOS:IsOfficerByName): a member cannot cancel the officers' jobs.
function Family:_OnTook(sender, guild, _, fields)
    local name = Family.InviteName(fields[1])
    if not name or guild ~= self._mineEntry or not GuildOS:IsOfficerByName(sender) then return end
    local R = GuildOS.Recruitment
    if R and R.FamilyTaken then R:FamilyTaken(GuildOS:SenderName(name) or name) end
end

----------------------------------------------------------------------
-- Sending a player to another guild of the family, by hand
----------------------------------------------------------------------
-- The hand-off above happens by itself, and only while the main is full. A family officer may also send anybody to
-- any other guild of the family (the main included), whenever: the player asked in the main and the branch has room,
-- a friend wants to be with theirs in the branch, the join request reached the wrong guild. The same job travels the
-- same way, as "fwd" (Family:_OnInvite), and the officers of that guild invite with their key press or click.
-- Entry points: /gos family send <name> [guild], the game's right-click menu on a name (Compat.ModifyPlayerMenus,
-- where the client has the menu system that takes it), and the join requests' Send button (UI/JoinRequests.lua).

-- Whether this character may send a player to another guild of the family: a family is in force and our rank is an
-- officer's of the family (Family:IsOfficer, the main's rule through `ranks`).
function Family:CanForward()
    local fam = self:Get()
    if not fam then return false end
    local _, _, rank = GetGuildInfo("player")
    return self:IsOfficer(self._mineEntry, rank)
end

-- The family's guilds other than ours, in the list's order (the main first): names.
function Family:OtherGuilds()
    local out = {}
    for _, g in ipairs(self:Guilds()) do
        if g.name ~= self._mineEntry then out[#out + 1] = g.name end
    end
    return out
end

-- Pure. The guild a forward goes to: `want` when it names another guild of the family than `mine` (nil when it names
-- none, or ours); with no `want`, the branch taking newcomers while the main is full (recruitTo), else the one the
-- site marks as taking newcomers (`recruits`), else the branch with the most room (cap - members, both known, some
-- left), else the first other guild of the list.
function Family.ForwardTarget(fam, mine, want)
    if type(fam) ~= "table" or type(fam.guilds) ~= "table" then return nil end
    local function other(g) return g and g.name ~= mine and g.name or nil end
    if want ~= nil then return other(Family.GuildOf(fam, want)) end
    local to = other(Family.GuildOf(fam, Family.Recruit(fam)))
    if to then return to end
    local best, room, first
    for _, g in ipairs(fam.guilds) do
        if g.name ~= mine then
            first = first or g.name
            if g.recruits then return g.name end
            local left = not g.main and g.members and g.cap and g.cap - g.members or nil
            if left and left > 0 and (not room or left > room) then best, room = g.name, left end
        end
    end
    return best or first
end

-- Pure. "/gos family send"'s words: (name, guild or nil). The guild is the longest run of last words that names a
-- guild of the family (guild names have spaces, and so do WoW: Forever's characters, "Ana Lima"). With none, a name
-- is one word (two on a client of surnames) and what follows is a guild the family does not have: returned as the
-- guild, so Family:Forward says so instead of reading it as part of the name.
function Family.ParseSend(fam, text, surnames)
    local words = {}
    for w in tostring(text or ""):gmatch("%S+") do words[#words + 1] = w end
    if #words == 0 then return nil end
    for k = 1, #words - 1 do
        local guild = table.concat(words, " ", k + 1)
        local g = Family.GuildOf(fam, guild)
        if g then return table.concat(words, " ", 1, k), g.name end
    end
    local n = surnames and math.min(2, #words) or 1
    local rest = #words > n and table.concat(words, " ", n + 1) or nil
    return table.concat(words, " ", 1, n), rest
end

-- The officer's switch, this character's (GuildOSDB.familyWhisper[character]): whether a forward whispers the player
-- where they go. Ticked where the send happens (the join requests' Send menu, the right-click menu, /gos family send
-- -w | -nw) and in Settings › Chat. OFF by default: the officer may want to tell them in their own words. Before it was
-- per character, the guild's switch (db.familyPrefs.forwardWhisper) said it: still read until this character sets its own.
local function charKey() return GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName(), GuildOS:RealmName()) end
function Family:ForwardWhispers()
    local per = type(GuildOSDB) == "table" and type(GuildOSDB.familyWhisper) == "table" and GuildOSDB.familyWhisper[charKey()]
    if per ~= nil then return per == true end
    local db = GuildOS.db
    return db ~= nil and type(db.familyPrefs) == "table" and db.familyPrefs.forwardWhisper == true
end

function Family:SetForwardWhispers(on)
    if type(GuildOSDB) ~= "table" then return end
    GuildOSDB.familyWhisper = type(GuildOSDB.familyWhisper) == "table" and GuildOSDB.familyWhisper or {}
    GuildOSDB.familyWhisper[charKey()] = on and true or false
end

-- The officers' own whisper text (Settings › Chat), the guild's: nil for the default. %s is our guild, then the guild
-- the player goes to.
Family.WHISPER_MAX = 200
function Family:WhisperTemplate()
    local db = GuildOS.db
    local t = db and type(db.familyPrefs) == "table" and db.familyPrefs.whisperText
    return type(t) == "string" and t ~= "" and t or nil
end

function Family:SetWhisperTemplate(text)
    local db = GuildOS.db
    if not db then return end
    db.familyPrefs = type(db.familyPrefs) == "table" and db.familyPrefs or {}
    text = type(text) == "string" and strtrim((text:gsub("[|%c]", ""))) or ""
    db.familyPrefs.whisperText = text ~= "" and GuildOS:CutBytes(text, Family.WHISPER_MAX) or nil
end

-- Pure. The whisper from a template: each %s takes the next of (mine, target), %% is a percent sign, any other % stays
-- as typed (an officer's text never breaks a format). Never a bar, nothing past the game's 255 bytes.
function Family.WhisperText(tpl, mine, target)
    local args, i = { tostring(mine or ""), tostring(target or "") }, 0
    local out = tostring(tpl or ""):gsub("%%(.?)", function(c)
        if c == "s" then i = i + 1; return args[i] or "" end
        if c == "%" then return "%" end
        return "%" .. c
    end)
    return GuildOS:CutBytes((out:gsub("[|%c]", "")), 255)
end

-- What a forward whispers the player: the officers' text, else the default (that ours is full, where it is).
function Family:WhisperFor(target)
    local fam, mine = self:Get(), self._mineEntry
    local tpl = self:WhisperTemplate()
    if not tpl then
        tpl = (fam and fam.full and mine == fam.main and target ~= fam.main)
            and L["Hi! %s is full, so I've passed your request to %s; an officer there will invite you."]
            or L["Hi! I've passed your request from %s to %s, a guild of the same family; an officer there will invite you."]
    end
    return Family.WhisperText(tpl, mine, target)
end

-- Sends `name` to `toGuild`'s officers (Family.ForwardTarget's default when nil): a job on the family channel they
-- accept with a key press or a click. Only a family officer, from a click or a typed command: where the channel takes
-- no addon message (WoW: Forever) the job is a line of the channel inside that key press (Family:SayJob). The officer
-- is told what happened, honestly: sent and who of that guild was heard, sent with nobody of it heard (then that who
-- is online cannot be told, never that nobody is), or not sent and why
-- (not in the channel, the channel too busy, chat held by the game). Whether the job went.
-- `whisper`: true or false for this send (and remembered, Family:SetForwardWhispers), nil for the switch as it is.
function Family:Forward(name, toGuild, whisper)
    local fam = self:Get()
    if not fam then
        GuildOS:Print(L["This guild is in no family."])
        return false
    end
    if not self:CanForward() then
        GuildOS:Print(L["Only an officer of the family can send a player to another guild of it."])
        return false
    end
    local full = Family.InviteName(type(name) == "string" and strtrim(name) or nil)
    if not full then
        GuildOS:Print(string.format(L["%s is not a character's name."], (tostring(name or ""):gsub("[|%c]", ""))))
        return false
    end
    local target = Family.ForwardTarget(fam, self._mineEntry, toGuild)
    if not target then
        GuildOS:Print(string.format(L["No other guild of the family is called %s. The family: %s."], (tostring(toGuild or "?"):gsub("[|%c]", "")),
            table.concat(self:OtherGuilds(), ", ")))
        return false
    end
    local _, ti = Family.GuildOf(fam, target)
    -- One message of a kind from one sender every SENDER_GAP, or the others drop it (Family:_OnAddon): a second name
    -- sent at once waits its turn. Whether the channel takes it is known now; the wait cannot change that much.
    local ready, why = self:_SendReady()
    local t = clock()
    local wait = math.max(0, (self._fwdNext or 0) - t)
    local sent = false
    -- The main's officer threshold as this client knows it: a branch's officers read it from the job (Family:_OnInvite).
    local job = { full, ti, self:MainOfficerMax() }
    if ready then
        sent = true
        self._fwdNext = t + wait + Family.SENDER_GAP + 0.5
        -- Always from a timer, never inside the click or command: Compat.ChannelAddonOK vouches for a timer's addon
        -- message on the channel, and on WoW: Forever /gos debug probe channel measured the command's not sent while
        -- the timer's came back (GuildOSDB.probeChannel { click = false, heard = { timer = true } }).
        GuildOS.Compat.After(wait, function() Family:Send("fwd", job, "NORMAL") end)
        -- And the line from this key press too: the probe only heard the sender's OWN timer message come back, and in
        -- game (v2.9.21) an officer of the other guild never got a job sent that way. The line reaches every client
        -- the family's /g reaches; the receiver takes one of the two (Family:_OnInvite).
        if wait == 0 then self:SayJob("fwd", job) end
    elseif why == "addon" or why == "held" then
        -- A line of the channel goes from this key press or click only: it cannot wait for the sender's gap.
        if wait > 0 then
            why = "throttled"
        elseif self:SayJob("fwd", job) then
            sent = true
            self._fwdNext = t + Family.SENDER_GAP + 0.5
        else
            why = "lockdown"
        end
    end
    local shown = GuildOS:SenderName(full) or full
    local heard = self:OfficersHeard(target, 3)
    if not sent and why == "throttled" then
        GuildOS:Print(string.format(L["%s could not be sent: the family channel is busy. Try again in a few seconds."], shown))
    elseif not sent and why == "lockdown" then
        GuildOS:Print(string.format(L["%s could not be sent: the game is holding chat messages right now (combat or an encounter). Try again in a moment, or ask an officer of %s to invite them."],
            shown, target))
    elseif not sent then
        GuildOS:Print(string.format(L["%s could not be sent: this character is not in the family channel (/gos family join). Ask an officer of %s to invite them."],
            shown, target))
    elseif #heard > 0 then
        GuildOS:Print(string.format(L["Sent %s to %s's officers (%s)."], shown, target, table.concat(heard, ", ")))
    else
        -- Nobody of that guild heard is no proof nobody is on: their hellos go only where their own client's channel
        -- takes addon messages (Compat.ChannelAddonOK, measured per client on WoW: Forever), and a sent job reached
        -- the player before while this said "no officer online". So never "nobody online": only that it cannot be told.
        GuildOS:Print(string.format(L["Sent %s to %s's officers on the family channel. This client cannot tell which of them are online: if nobody invites them, ask an officer of %s."],
            shown, target, target))
    end
    if whisper ~= nil then self:SetForwardWhispers(whisper) end
    -- From this click or key press, never a timer: WoW: Forever drops a chat line an addon sends from one (#61).
    if sent and self:ForwardWhispers() then
        local reply = self:WhisperFor(target)
        local to = GuildOS:WhisperTarget(full)
        local Q = GuildOS.WhisperQueue
        if Q and Q.SendNow then Q:SendNow(to, reply) else GuildOS.Compat.SendWhisper(reply, to) end
    end
    return sent
end

-- The right-click menu's entry (Compat.ModifyPlayerMenus): "Send to family guild", one line a guild. Nothing for a
-- member, with no family, or for a name a job could not carry.
function Family:_PlayerMenu(name)
    if not (name and self:Active() and self:CanForward() and Family.InviteName(name)) then return nil end
    local items = {}
    for _, g in ipairs(self:OtherGuilds()) do
        items[#items + 1] = { text = g, func = function() Family:Forward(name, g) end }
    end
    items[#items + 1] = { text = L["Whisper the player where they go"],
                          check = { get = function() return Family:ForwardWhispers() end,
                                    set = function(on) Family:SetForwardWhispers(on) end } }
    return { title = L["Send to family guild"], items = items }
end

----------------------------------------------------------------------
-- /gos family
----------------------------------------------------------------------
-- What to send the maintainer when the family fails: never the key.
function Family:StatusReport(at)
    at = at or now()
    local fam = self:Get()
    if not fam then
        local site = self:SiteFamily()
        local I = GuildOS.CompanionImport
        local block = I and I.GuildBlock and I:GuildBlock()
        local what
        if site then
            what = "names another guild's"
        elseif site == false then
            what = "names none"
        elseif type(block) == "table" and block.family == nil then
            what = "names none once (the family ends only if a later block names none too)"
        elseif type(block) == "table" and block.family ~= nil then
            -- There and refused (Family.Read): say what the addon needs, never the key.
            local f = type(block.family) == "table" and block.family or nil
            local n = f and type(f.guilds) == "table" and #f.guilds or 0
            what = string.format("family refused (%d guild%s listed; needs the main and 1 to %d confirmed branches, "
                .. "each branch's ranks, and this guild among them)", n, n == 1 and "" or "s", Family.MAX_GUILDS - 1)
        else
            what = "none (the companion is off, or brought no block for this guild this week)"
        end
        local off = not GuildOS:StillOnGuildDB() and " · this character changed guild: /reload" or ""
        return { "family: none · companion block: " .. what .. off
            .. (goneOf(GuildOS.db) and (" · ended at v" .. goneOf(GuildOS.db).version) or "") }
    end
    local out = {}
    local names = {}
    for i, g in ipairs(fam.guilds) do
        names[i] = g.name .. (g.name == self._mineEntry and " (us)" or "")
            .. (g.members and string.format(" %d/%s", g.members, tostring(g.cap or "?")) or "")
    end
    out[#out + 1] = string.format("family: %s · source: %s · version %d%s", table.concat(names, " · "),
        fam.relayed and ("relay" .. (type(fam.by) == "string" and (" of " .. fam.by) or "")) or "site", fam.version,
        fam.full and (" · full, recruits to " .. tostring(fam.recruitTo or "-")) or "")
    local index, e = self:ChannelIndex(), self._joinError
    local held, left = GuildOS.Compat.ChannelHeld(self:ChannelName())
    out[#out + 1] = string.format("channel: %s · joined: %s%s%s", tostring(self:ChannelName()), index and ("yes (#"
        .. index .. ")") or "no", e and (" · refused: " .. e.reason) or "",
        held and string.format(" · messages held %ds", math.ceil(left)) or "")
    -- The automatic channel check (Probe:AutoChannel): on, pending or off and why, always said (#535).
    local check = link() and link().ChannelCheckText and link().ChannelCheckText()
    if check then out[#out + 1] = check end
    local s = self.stats
    if link().SharedPress and link().SharedPress() then
        out[#out + 1] = "one channel line a key press (probed): each /g goes on the family's channel or the alliance's, in turn"
    end
    out[#out + 1] = string.format("family /g: %s · sent %d · unsent %d · heard %d · shown %d · dropped %d · hidden %d"
        .. " · messages sent %d, dropped %d · main officers 0-%d", self:Bridge() and "shown" or "hidden", s.sent,
        s.unsent, s.heard, s.shown, s.dropped, s.withheld, s.msgs, s.msgDropped, self:MainOfficerMax())
    local d, parts = s.drop, {}
    for _, k in ipairs(Family.DROPS) do parts[#parts + 1] = k .. " " .. (d[k] or 0) end
    out[#out + 1] = "not shown / not delivered: " .. table.concat(parts, " · ")
    if link().ClassText then out[#out + 1] = link().ClassText() end
    out[#out + 1] = string.format("your /g echo: sent %d · confirmed %d · lost %d%s", s.echo.sent, s.echo.confirmed,
        s.echo.lost, self:OnePerPress() and " · one line a key press" or "")
    for _, g in ipairs(fam.guilds) do
        local last = self:LastHeard(g.name)
        if g.name ~= self._mineEntry then
            out[#out + 1] = "  " .. g.name .. ": " .. (last and string.format("last /g %ds ago from %s", at - last.t, last.who)
                or "not heard this session") .. (g.main and "" or (fam.ranks[g.name] and " · ranks mapped" or " · no ranks"))
        end
    end
    return out
end

function Family:HandleCommand(args)
    local verb, rest = strtrim(args or ""):match("^(%S*)%s*(.*)$")
    verb = (verb or ""):lower()
    if verb == "gchat" then
        local sub = strtrim(rest or ""):lower()
        if sub == "on" or sub == "off" then self:SetBridge(sub == "on") end
        GuildOS:Print(self:Bridge() and L["Family /g: shown"] or L["Family /g: hidden"])
    elseif verb == "join" then
        if not self:Active() then
            GuildOS:Print(L["This guild is in no family."])
        else
            self:Rejoin()
            GuildOS:Print(L["Joining the family channel..."])
        end
    elseif verb == "send" then
        -- /gos family send <name> [guild]: an officer's hand-off by hand (Family:Forward).
        local whisper
        rest = (" " .. (rest or "") .. " "):gsub("%s%-(n?)w%f[%s]", function(n) whisper = n == ""; return " " end)
        local name, guild = Family.ParseSend(self:Get(), rest, GuildOS.Client.has.surnames)
        if not name then
            GuildOS:Print(L["Usage: /gos family send <name> [guild] [-w | -nw]"])
        else
            self:Forward(name, guild, whisper)
        end
    elseif verb == "status" or verb == "" then
        for _, line in ipairs(self:StatusReport()) do GuildOS:Print(line) end
    else
        GuildOS:Print(L["Usage: /gos family [status | join | gchat on|off | send <name> [guild]]"])
    end
end

----------------------------------------------------------------------
-- Lifecycle
----------------------------------------------------------------------
-- The watchdog (every JOIN_RETRY seconds): the channel, the hello, and while no family is held an ask now and then.
function Family:_Tick()
    if not GuildOS.db then return end
    GuildOS:SafeCall(Family.EnsureJoined, Family)
    if not Family._hiSaid then GuildOS:SafeCall(Family.SayHi, Family) end
    -- No family held: the guild is asked again now and then (ADR-0049).
    if Family._askedAt and not Family:Active() and clock() - Family._askedAt >= Family.ASK_EVERY then
        GuildOS:SafeCall(Family.Ask, Family)
    end
end

function Family:Initialize()
    pcall(GuildOS.Compat.RegisterAddonPrefix, Family.PREFIX)
    -- Every client carries the guild's /g where the channel takes addon messages (audit C1, Modules/ChatRelay.lua).
    if GuildOS.ChatRelay then
        GuildOS.ChatRelay:Register({
            id = "fam",
            ready = function() return Family:Active() and Family:ChannelIndex() ~= nil end,
            index = function() return Family:ChannelIndex() end,
            mine = function() return Family:Mine() end,
            isChannel = function(base) return Family:_Filter(base) end,
            deliver = function(author, line)
                Family:_OnChannel(line, author, nil, nil, nil, nil, nil, nil, Family:ChannelName(), nil, nil, nil, true)
            end,
        })
    end
    self:OnMessage("hi", function(...) Family:_OnHi(...) end)
    self:OnMessage("inv", function(...) Family:_OnInvite(...) end)
    self:OnMessage("fwd", function(sender, guild, rank, fields, gi) Family:_OnInvite(sender, guild, rank, fields, gi, true) end)
    self:OnMessage("took", function(...) Family:_OnTook(...) end)
    -- "Send to family guild" on a player's name, where the client's menus take it (Compat.ModifyPlayerMenus).
    GuildOS.Compat.ModifyPlayerMenus(function(name) return Family:_PlayerMenu(name) end)
    -- A notice may come with no base name (arg9 empty, #466): then the "5. Name" of arg4 says whose it is.
    local function hide(_, _, _, _, _, chanString, _, _, _, _, chanBaseName)
        if (chanBaseName == nil or chanBaseName == "") and type(chanString) == "string"
            and not GuildOS.Compat.IsSecret(chanString) then
            chanBaseName = chanString:match("^%d+%.%s*(.+)$") or chanString
        end
        return Family:_Filter(chanBaseName)
    end
    for _, event in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE",
                              "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER" }) do
        GuildOS.Compat.AddChatFilter(event, hide)
    end
    local f = CreateFrame("Frame")
    for _, event in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE", "CHAT_MSG_ADDON",
                              "CHAT_MSG_SYSTEM", "CHANNEL_UI_UPDATE", "PLAYER_ENTERING_WORLD", "PLAYER_GUILD_UPDATE",
                              "GUILD_ROSTER_UPDATE" }) do
        GuildOS.Compat.RegisterEvent(f, event)
    end
    f:SetScript("OnEvent", function(_, event, ...)
        if event == "CHAT_MSG_CHANNEL" then
            -- Every General and Trade line comes here: only the family channel's costs a table.
            if not Family:_Filter((select(9, ...))) then return end
            local args = { ... }
            GuildOS:SafeCall(function() Family:_OnChannel(unpack(args, 1, 12)) end)
        elseif event == "CHAT_MSG_ADDON" then
            local prefix, text, channel, sender, target, _, localID, channelName = ...
            if prefix ~= Family.PREFIX or channel ~= "CHANNEL" then return end
            if GuildOS.Compat.IsSecret(text, sender, target, localID, channelName) then return end
            local index = Family:ChannelIndex()
            local base = type(channelName) == "string" and channelName ~= "" and channelName
                or (type(target) == "string" and (target:match("^%d+%.%s*(.+)$") or target)) or nil
            if (index and localID == index) or Family:_Filter(base) then
                GuildOS:SafeCall(function() Family:_OnAddon(text, sender) end)
            end
        elseif event == "CHAT_MSG_CHANNEL_JOIN" then
            local _, author, _, _, _, _, _, _, base, _, _, guid = ...
            if GuildOS.Compat.IsSecret(author, base) or not Family:_Filter(base) then return end
            GuildOS:SafeCall(function() Family:_OnJoin(author, guid) end)
        elseif event == "CHAT_MSG_CHANNEL_LEAVE" then
            local _, author, _, _, _, _, _, _, base = ...
            if GuildOS.Compat.IsSecret(author, base) or not Family:_Filter(base) then return end
            GuildOS:SafeCall(function() Family:_OnLeave(author) end)
        elseif event == "CHAT_MSG_CHANNEL_NOTICE" then
            local notice, _, _, channelString, _, _, _, _, base = ...
            if GuildOS.Compat.IsSecret(notice, channelString, base) then return end
            GuildOS:SafeCall(function() Family:_OnNotice(notice, (base ~= nil and base ~= "") and base or channelString) end)
        elseif event == "CHAT_MSG_SYSTEM" then
            local msg = ...
            if GuildOS.Compat.IsSecret(msg) then return end
            if not Family._chan or not Family:Active() then
                GuildOS:SafeCall(function() Family:_OnOnline(msg) end)
            end
            if not Family._chan then return end
            GuildOS:SafeCall(function() Family:_OnSystem(msg) end)
        elseif event == "PLAYER_GUILD_UPDATE" then
            -- Another guild now (#471): the old one's family is not in force (Get), and its channel goes at once.
            if GuildOS.db and not GuildOS:StillOnGuildDB() then
                Family._mineOf, Family._chanFor = nil, nil
                GuildOS:SafeCall(Family.LeaveStale, Family)
            end
        elseif event == "GUILD_ROSTER_UPDATE" then
            GuildOS:Coalesce("family.roster", Family.UI_GAP, function() GuildOS:SafeCall(Family._OnRoster, Family) end)
        elseif event == "CHANNEL_UI_UPDATE" then
            GuildOS:Coalesce("family.join", Family.UI_GAP, function()
                GuildOS:SafeCall(Family._FreeSlot, Family)
                GuildOS:SafeCall(Family.EnsureJoined, Family)
            end)
        elseif not Family._started then
            Family._started = true
            for _, delay in ipairs({ 4, 10, 20 }) do
                GuildOS.Compat.After(delay, function() GuildOS:SafeCall(Family.EnsureJoined, Family) end)
            end
            GuildOS.Compat.After(Family.ASK_DELAY, function()
                GuildOS:SafeCall(Family.LeaveForeign, Family)
                GuildOS:SafeCall(Family.Ask, Family)
            end)
            GuildOS.Compat.After(Family.HI_DELAY, function() GuildOS:SafeCall(Family.SayHi, Family) end)
        end
    end)
    GuildOS.Compat.NewTicker(Family.JOIN_RETRY, function() Family:_Tick() end)
    if GuildOS.SyncService then
        GuildOS.SyncService:On("family", function(env, sender) Family:OnSync(env, sender) end)
    end
end

-- The family's channel is the one a held join of ours may still go to (#494): a family that ended or a key that changed
-- while the join waited for the game's channels calls it off.
if GuildOS.RegisterOwnChannel then
    GuildOS:RegisterOwnChannel(function()
        if not GuildOS.db then return nil end
        local name = Family:ChannelName()
        if name then return name, Family:ChannelPassword() end
        return nil
    end)
end
