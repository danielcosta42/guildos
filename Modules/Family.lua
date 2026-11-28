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
-- channel and `version` turns when a branch joins or leaves.
-- The last one the block named is kept (db.familySite), so a login before the block is readable keeps it, and a
-- read block that names none ends it. Members without the companion get it from the guild, as the alliance's code
-- (SyncService "family"): only an officer whose own client reads it sends it ("site"), the sync takes it from
-- officers only, it is checked again on receipt, and the newest (version, then the block's time) wins; its end
-- travels the same way ("gone"). A member asks at login ("ask").
--
-- WHAT IT DOES:
--   * The family's guilds are ours (Family:IsFamilyGuild, SameGuildName's comparison): the account's own characters
--     in the other guilds are one person (Family:SamePerson / AltsOf, on the member's card), the badge in Members.
--   * Ranks are the main's (Family:MainRankOf): a branch's rank index maps through `ranks`, and the main's officer
--     rule says who is an officer of the family (Family:IsOfficer), for what will travel between the family's
--     guilds. The guild channel's checks stay as they are (GuildOS:IsOfficerByName).
--   * Recruiting: while the main is full (`full`, `recruitTo`), a keyword whisper to a main's officer is answered
--     "<main> is full: you will be invited to <branch>", nothing is invited into the full main, and the officer is
--     told to ask one of the branch's officers.
----------------------------------------------------------------------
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
Family.ASK_DELAY  = 14      -- seconds after login before asking the guild
Family.ANSWER_MAX = 4
Family.ASK_GAP    = 30
Family.GONE_TELL  = 30 * 86400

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
                     main = g.main == true or nil, self = g.self == true or nil, recruits = g.recruits == true or nil }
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
function Family:SiteFamily()
    local I = GuildOS.CompanionImport
    local block = I and I.GuildBlock and I:GuildBlock()
    if type(block) ~= "table" then return nil end
    if block.family == nil then return false end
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

-- The main's officer threshold: ours in the main; in a branch 1 (the guild master and the first officer rank) until
-- the main's officers can say theirs between the guilds.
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

----------------------------------------------------------------------
-- The site's family, and the guild's relay of it
----------------------------------------------------------------------
local function sameFamily(a, b)
    if not (a and b) or a.key ~= b.key or a.version ~= b.version or a.main ~= b.main or a.full ~= b.full
       or a.recruitTo ~= b.recruitTo or #a.guilds ~= #b.guilds then
        return false
    end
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

-- Brings the family held up to this client's block. True when it changed.
function Family:SyncSite()
    local db = GuildOS.db
    if not db then return false end
    local site = self:SiteFamily()
    if site == nil then return false end
    local held = db.familySite
    if site then
        if type(held) == "table" and sameFamily(held, site) then
            if held.relayed then held.relayed = nil end
            held.at = site.at or held.at
            return false
        end
        db.familySite = site
        db.familyGone, db.familyGoneOwn, db.familyGoneAt = nil, nil, nil
    else
        if type(held) ~= "table" then return false end
        db.familySite = nil
        if not held.relayed then
            db.familyGone, db.familyGoneOwn, db.familyGoneAt = held.version, true, now()
        end
    end
    self:_Changed()
    self:PublishSite()
    return true
end

-- An officer whose own block reads it tells the guild: the family, or its end (only one its own block saw end).
function Family:PublishSite()
    local SS = GuildOS.SyncService
    if not (SS and GuildOS:IsOfficer()) then return false end
    local site = self:SiteFamily()
    if site == nil then return false end
    if site then
        SS:Publish("family", "site", { f = site, at = site.at }, { priority = "ALERT" })
        return true
    end
    local db = GuildOS.db
    if not (db.familyGone and db.familyGoneOwn) or now() - (tonumber(db.familyGoneAt) or 0) > Family.GONE_TELL then
        return false
    end
    SS:Publish("family", "site", { gone = db.familyGone }, { priority = "ALERT" })
    return true
end

-- An officer's relay. Never over this client's own block; checked again (Read, with our guild); an older version,
-- or the same one from an older block, never replaces what is held; a version the guild saw end does not come
-- back. An end ends only a relayed family of that version or older.
function Family:_TakeSite(d, sender)
    self._siteHeard = clock()
    local db = GuildOS.db
    if type(d) ~= "table" or not db then return false end
    if type(sender) ~= "string" or not GuildOS:IsOfficerByName(sender) then return false end
    if self:SiteFamily() ~= nil then return false end
    local held = type(db.familySite) == "table" and db.familySite or nil
    if d.gone ~= nil then
        local v = int(d.gone, 1, Family.ID_MAX)
        if not v or not held or not held.relayed or held.version > v then return false end
        db.familySite, db.familyGone, db.familyGoneOwn = nil, v, nil
        self:_Changed()
        return true
    end
    local fam = Family.Read(d.f, myGuild())
    if not fam then return false end
    fam.at = GuildOS.Finite(d.at)
    if db.familyGone and fam.version <= db.familyGone then return false end
    if held then
        if fam.version < held.version then return false end
        if fam.version == held.version and ((fam.at or 0) < (held.at or 0) or sameFamily(fam, held)) then
            return false
        end
    end
    fam.relayed = true
    db.familySite = fam
    self:_Changed()
    return true
end

-- A member asked at login with the version and block time it holds: an officer whose own block says otherwise
-- answers after a moment, unless another officer did first.
function Family:_Answer(version, at)
    if not (GuildOS.SyncService and GuildOS:IsOfficer()) then return end
    local site = self:SiteFamily()
    if site == nil then return end
    version, at = tonumber(version) or 0, tonumber(at) or 0
    if site and site.version == version and (site.at or 0) <= at then return end
    if not site and not (version > 0 and GuildOS.db.familyGoneOwn and (GuildOS.db.familyGone or 0) >= version) then
        return
    end
    local asked = clock()
    self._siteHeard = nil
    GuildOS.Compat.After(math.random() * Family.ANSWER_MAX, function()
        if (self._siteHeard or -1) >= asked then return end
        self:PublishSite()
    end)
end

function Family:Ask()
    local t = clock()
    if self._askedAt and t - self._askedAt < Family.ASK_GAP then return end
    if not (GuildOS.SyncService and IsInGuild and IsInGuild()) then return end
    self._askedAt = t
    local held = GuildOS.db.familySite
    GuildOS.SyncService:Publish("family", "ask", { version = type(held) == "table" and held.version or 0,
                                                  at = type(held) == "table" and held.at or 0 })
    if not self._toldSite and GuildOS:IsOfficer() then
        self._toldSite = true
        self:PublishSite()
    end
end

function Family:OnSync(env, sender)
    local d = env and env.data
    if type(d) ~= "table" then return end
    if env.act == "site" then
        self:_TakeSite(d, sender)
    elseif env.act == "ask" then
        self:_Answer(d.version, d.at)
    end
end

function Family:_Changed()
    self._mineOf = nil
    if self.onChange then pcall(self.onChange) end
end

----------------------------------------------------------------------
-- One person in the family's guilds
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

-- Whether two member keys are one person: both characters of this account (AltAutoDetect's registry).
function Family:SamePerson(a, b)
    if type(a) ~= "string" or type(b) ~= "string" or a == b then return a == b end
    local own = self:OwnChars()
    return own[a] ~= nil and own[b] ~= nil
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
-- A keyword whisper reached a full main's officer (Recruitment:_HandleKeywordWhisper): the newcomer is told where
-- they go and this officer whom to ask. Whether it was handed off.
function Family:HandOff(sender, author)
    local branch, main = self:Redirect()
    if not branch or type(sender) ~= "string" or sender == "" then return false end
    local reply = string.format(L["%s is full. You will be invited to %s, the family's other guild."], main, branch)
    local Q = GuildOS.WhisperQueue
    if Q and Q.Push then Q:Push(author or sender, reply, "high") else GuildOS.Compat.SendWhisper(reply, author or sender) end
    GuildOS:Print(string.format(L["%s is full: %s goes to %s. Ask an officer of %s to invite them."], main, sender,
        branch, branch))
    return true
end

----------------------------------------------------------------------
-- Lifecycle
----------------------------------------------------------------------
Family.SYNC_GAP = 20   -- seconds between two looks at the block

function Family:Initialize()
    local f = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(f, "PLAYER_ENTERING_WORLD")
    f:SetScript("OnEvent", function()
        if Family._started then return end
        Family._started = true
        GuildOS.Compat.After(4, function() GuildOS:SafeCall(Family.SyncSite, Family) end)
        GuildOS.Compat.After(Family.ASK_DELAY, function() GuildOS:SafeCall(Family.Ask, Family) end)
    end)
    GuildOS.Compat.NewTicker(Family.SYNC_GAP, function()
        if GuildOS.db then GuildOS:SafeCall(Family.SyncSite, Family) end
    end)
    if GuildOS.SyncService then
        GuildOS.SyncService:On("family", function(env, sender) Family:OnSync(env, sender) end)
    end
end
