----------------------------------------------------------------------
-- Guild OS - Every client carries the guild's /g (audit C1, issue #618)
--
-- The shared /g of the alliance (Modules/AllianceLink.lua) and of the family (Modules/Family.lua) crosses only when
-- the speaker's own client says it on the hidden channel, inside the key press that sends it. A line from a member
-- without Guild OS, from a macro, or from a client in a chat lockdown never crossed, and nothing kept it for later.
--
-- Where the hidden channel takes an addon message from a timer (Compat.ChannelAddonOK: retail and TBC Anniversary,
-- WoW: Forever once the channel probe measured it working), every client of the guild that sees a /g line from a
-- guildmate offers to carry it: it waits RELAY_WAIT seconds and a random part of RELAY_SPREAD more, and carries the
-- line only if nobody did meanwhile, neither its speaker on the channel nor another client's relay. The relay is an
-- addon message (PREFIX) on the same channel, the speaker's name and the same channel line the speaker's client
-- would have said (AllianceLink.Encode, protocol 2, naming the relaying client's own guild). Who receives it draws
-- it as the speaker's line, through the same path, once: a line heard twice (the speaker's and a relay) is drawn
-- the first time only (ChatRelay:Arrived).
--
-- No two clients read one line alike (#729): the game colours a quest link by the reader's level, and the mature
-- language filter writes other symbols over a word on each client that has it on. So a line is compared by
-- LineText (no colours, a link by what it points to) and SameLine (symbols of the filter stand for any letters).
-- A client whose copy came filtered waits longer, so the one that carries the line has the speaker's words.
--
-- Trust is the channel's, as for a line said there: only who holds the key is on it. A relay counts only for the
-- relaying client's own guild (the line's code is checked against the guild it names, as any line is) and never
-- names the relaying client itself as the speaker (that client would have said it).
--
-- The carried line has no GUID, so whoever draws it cannot tell the speaker's class (#726). The guildmate who carries
-- it can: before the line goes a message of its own, "2", the speaker, the class, at most once in CLASS_EVERY for a
-- speaker on a channel. Clients from before it know only "1" and leave it alone.
--
-- WoW: Forever, where the channel takes no addon message: the player's own part that did not go (a chat lockdown in
-- combat, the press's limit) goes with the next /g the player sends, when that press has a line to spare
-- (AllianceLink:Say).
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local Relay = {}
GuildOS.ChatRelay = Relay

Relay.PREFIX       = "GuildOSRly"   -- 10 bytes, under the game's 16
Relay.PROTO        = "1"
Relay.CLASS_PROTO  = "2"
Relay.CLASS_EVERY  = 600     -- seconds the class of a speaker said on a channel is not said again there
Relay.RELAY_WAIT   = 3       -- seconds a line has to cross on its own before anybody offers to carry it
Relay.RELAY_SPREAD = 4       -- and a random part of this more, so one client carries it, not all
Relay.SEEN_WINDOW  = 20      -- seconds a line counts as carried (or drawn) on a channel
Relay.SEEN_MAX     = 300     -- lines waiting to be carried, and speakers remembered on a channel
Relay.PER_MINUTE   = 20      -- relays one client sends a minute at most
Relay.KEY_CHARS    = 48      -- of a line's text that say "the same line"
Relay.MASK_MIN     = 3       -- symbols in a row that read as a word the mature language filter wrote over

Relay.stats = { offered = 0, relayed = 0, skipped = 0, heard = 0, twice = 0, refused = 0 }
Relay.targets = {}   -- [id] = { id, ready(), index(), mine(), deliver(author, line) }, from AllianceLink and Family
Relay.seen = {}      -- [id] = { [speaker] = { { text = LineText, author = t?, relay = t? }, ... } }
Relay.seenN = {}
Relay.told = {}      -- [id] = { [speaker] = t }: whose class was said on the channel, by us or by another client
Relay.queue = {}     -- lines waiting to be carried: { id, author, text, due }

local function clock() return (GetTime and GetTime()) or 0 end

-- A channel's target (AllianceLink and Family register one):
--   ready()            whether this client may carry the guild's /g there now: in the channel, sending the chat
--   index()            the channel's number, nil when not in it
--   mine()             this client's guild, as the channel names it
--   isChannel(base)    whether a channel's base name is this one's
--   deliver(author, line)   a relayed channel line, drawn as if `author` had said it there
function Relay:Register(t)
    if type(t) == "table" and type(t.id) == "string" then self.targets[t.id] = t end
end

-- Pure. The key of a speaker: as AllianceLink.Speaker names them, lower-case, without spaces, hyphens and apostrophes.
function Relay.Key(who)
    return (tostring(who or ""):gsub("[%s%-']", ""):lower())
end

-- Pure. A line's text as every client reads it alike: no colour codes, and a link by its kind and id alone (its colour,
-- and a quest's level or name, are the reader's).
function Relay.LineText(text)
    local s = tostring(text or "")
    s = s:gsub("|H([^:|]*):?([^:|]*)[^|]*|h.-|h", "<%1:%2>")
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", "")
    return s
end

-- The symbols the mature language filter writes over a word, one a letter.
local MASK = "[!@#%$%%%^&%*]"

-- Pure. A LineText's characters (UTF-8), and which of them the filter wrote: a run of MASK_MIN or more of its symbols,
-- not all the same one ("!!!" is a player's). The third value: whether there is any.
local function readChars(s)
    local chars, masked, any = {}, {}, false
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do chars[#chars + 1] = ch end
    local i = 1
    while i <= #chars do
        local j, mixed = i, false
        while chars[j] and chars[j]:find(MASK) do
            mixed = mixed or chars[j] ~= chars[i]
            j = j + 1
        end
        if mixed and j - i >= Relay.MASK_MIN then
            any = true
            for k = i, j - 1 do masked[k] = true end
        end
        i = math.max(j, i + 1)
    end
    return chars, masked, any
end

-- Pure. Whether a line came with a word the filter wrote over.
function Relay.IsFiltered(text)
    return select(3, readChars(Relay.LineText(text)))
end

-- Pure. Whether two LineTexts are one line: the same characters, but where the filter wrote over one of them. Read to
-- KEY_CHARS characters.
function Relay.SameLine(a, b)
    if a == b then return true end
    local ca, ma = readChars(a)
    local cb, mb = readChars(b)
    local na, nb = math.min(#ca, Relay.KEY_CHARS), math.min(#cb, Relay.KEY_CHARS)
    if na ~= nb then return false end
    for i = 1, na do
        if ca[i] ~= cb[i] and not ma[i] and not mb[i] then return false end
    end
    return true
end

-- Pure. The entry of `list` that is the line `text` (a LineText): the very same text first, else one that differs only
-- by the filter. An entry kept filtered takes the speaker's words once they are heard.
function Relay.FindLine(list, text)
    for _, e in ipairs(list) do
        if e.text == text then return e end
    end
    for _, e in ipairs(list) do
        if Relay.SameLine(e.text, text) then
            if Relay.IsFiltered(e.text) and not Relay.IsFiltered(text) then e.text = text end
            return e
        end
    end
    return nil
end

-- Pure. The relay as an addon message: "1", the speaker, the channel line, tab-separated. Nil when it does not fit.
function Relay.Encode(author, line)
    if type(author) ~= "string" or author == "" or author:find("[\t%c]") or type(line) ~= "string" then return nil end
    local msg = Relay.PROTO .. "\t" .. author .. "\t" .. line
    if #msg > 255 then return nil end
    return msg
end

-- Pure. (author, line) of a relay, or nil.
function Relay.Decode(msg)
    if type(msg) ~= "string" then return nil end
    local proto, author, line = msg:match("^(%d+)\t([^\t]+)\t(.+)$")
    if proto ~= Relay.PROTO or not author or author:find("%c") then return nil end
    return author, line
end

-- Pure. The class of a speaker as an addon message, and (speaker, class) of one, or nil.
function Relay.EncodeClass(author, class)
    if type(author) ~= "string" or author == "" or author:find("[\t%c]") then return nil end
    if type(class) ~= "string" or not class:match("^%u+$") then return nil end
    return Relay.CLASS_PROTO .. "\t" .. author .. "\t" .. class
end
function Relay.DecodeClass(msg)
    if type(msg) ~= "string" then return nil end
    local proto, author, class = msg:match("^(%d+)\t([^\t%c]+)\t(%u+)$")
    if proto ~= Relay.CLASS_PROTO then return nil end
    return author, class
end

-- Whether the class of `who` was said on channel `id` within CLASS_EVERY; `mark` records it as said now.
function Relay:ClassTold(id, who, mark)
    local t = clock()
    local s = self.told[id] or {}
    self.told[id] = s
    local k = tostring(who):lower()
    local told = s[k] ~= nil and t - s[k] <= Relay.CLASS_EVERY
    if mark then s[k] = t end
    return told
end

-- Somebody came to channel `id`, who heard no class said there: each is said again with its speaker's next line (#770).
function Relay:Joined(id)
    self.told[id] = nil
end

-- The class the guild's roster gives a guildmate, for a speaker whose GUID the game does not know yet (#770).
local function rosterClass(who)
    local GM = GuildOS.GuildManager
    local i = GM and GM.GetRosterIndex and GM:GetRosterIndex(who)
    if not i then return nil end
    return (select(11, GuildOS.RosterInfo(i)))
end

-- The lines of `who` on channel `id` still within SEEN_WINDOW, and none older.
local function linesOf(id, who, t)
    local s = Relay.seen[id]
    if not s then
        s = {}
        Relay.seen[id], Relay.seenN[id] = s, 0
    end
    local k = Relay.Key(who)
    local list = s[k]
    if not list then
        if Relay.seenN[id] >= Relay.SEEN_MAX then
            s = {}
            Relay.seen[id], Relay.seenN[id] = s, 0
        end
        Relay.seenN[id] = Relay.seenN[id] + 1
        list = {}
        s[k] = list
    end
    for i = #list, 1, -1 do
        if t - math.max(list[i].author or 0, list[i].relay or 0) > Relay.SEEN_WINDOW then table.remove(list, i) end
    end
    return list
end

-- A line arrived on channel `id`, from its speaker (`how` "author") or from a relay ("relay"), at `t`. Whether it is
-- to be drawn: a relayed line is drawn only when nothing of it arrived within SEEN_WINDOW; the speaker's own is drawn
-- unless a relay of it was drawn first and the speaker's has not come since (a speaker saying the same line twice is
-- drawn twice). Recorded either way.
function Relay:Arrived(id, who, text, how, t)
    t = t or clock()
    local list, line = linesOf(id, who, t), Relay.LineText(text)
    local e = Relay.FindLine(list, line)
    if not e then
        e = { text = line }
        list[#list + 1] = e
    end
    local fresh = function(v) return v and t - v <= Relay.SEEN_WINDOW end
    local draw
    if how == "relay" then
        draw = not fresh(e.author) and not fresh(e.relay)
    else
        draw = not (fresh(e.relay) and not fresh(e.author))
    end
    e[how] = t
    return draw
end

-- Whether a line of `who` was carried on channel `id` lately: said there by them, or relayed by somebody.
function Relay:Carried(id, who, text, t)
    t = t or clock()
    local e = Relay.FindLine(linesOf(id, who, t), Relay.LineText(text))
    if not e then return false end
    return (e.author and t - e.author <= Relay.SEEN_WINDOW) or (e.relay and t - e.relay <= Relay.SEEN_WINDOW) or false
end

-- A line of /g from a guildmate (CHAT_MSG_GUILD): offered to every channel this client may carry it on.
function Relay:OnGuildLine(text, author, guid)
    local Compat = GuildOS.Compat
    if Compat.IsSecret(text, author) or type(text) ~= "string" or type(author) ~= "string" or text == "" then return end
    local Link = GuildOS.AllianceLink
    if not Link or Link.IsMe(author) then return end
    if not Compat.ChannelAddonOK() then return end
    local who = Link.Speaker(author)
    local class = Link.ClassOfGuid and Link.ClassOfGuid(guid) or nil
    local t = clock()
    -- A copy the filter wrote over waits its turn after everybody whose copy has the speaker's words (#729).
    local wait = Relay.RELAY_WAIT + (Relay.IsFiltered(text) and Relay.RELAY_SPREAD + 1 or 0)
    for id, target in pairs(self.targets) do
        if target.ready() then
            self.stats.offered = self.stats.offered + 1
            if #self.queue >= Relay.SEEN_MAX then table.remove(self.queue, 1) end
            local item = { id = id, author = author, who = who, text = text, class = class,
                           due = t + wait + math.random() * Relay.RELAY_SPREAD }
            self.queue[#self.queue + 1] = item
            Compat.After(item.due - t + 0.05, function() GuildOS:SafeCall(Relay._Fire, Relay, item) end)
        end
    end
end

-- The line's turn: carried unless somebody did, within this client's budget.
function Relay:_Fire(item)
    for k = #self.queue, 1, -1 do
        if self.queue[k] == item then table.remove(self.queue, k) end
    end
    local target = self.targets[item.id]
    local Link = GuildOS.AllianceLink
    if not (target and Link) then return false end
    local mine = target.mine()
    -- The parts the speaker's client would have said: the first one stands for the line (a relay of each part).
    local parts = mine and Link.Split("G", Link.Code(mine), item.text, mine) or {}
    local _, _, firstText = Link.Decode(parts[1] or "")
    if self:Carried(item.id, item.who, firstText or item.text) then
        self.stats.skipped = self.stats.skipped + 1
        return false
    end
    local index = target.ready() and target.index()
    local Compat = GuildOS.Compat
    if not index or (Compat.InChatLockdown and Compat.InChatLockdown()) or not Compat.ChannelAddonOK() then
        self.stats.refused = self.stats.refused + 1
        return false
    end
    -- At most PER_MINUTE a minute from one client: a guild's busy evening is not a flood of ours.
    local t = clock()
    self._minute = (self._minute and t - self._minute.t < 60) and self._minute or { t = t, n = 0 }
    if self._minute.n >= Relay.PER_MINUTE then
        self.stats.refused = self.stats.refused + 1
        return false
    end
    local sent = false
    local told = #parts == 0 or self:ClassTold(item.id, item.who)
    local said = not told and Relay.EncodeClass(item.author, item.class or rosterClass(item.who))
    if said then
        self:ClassTold(item.id, item.who, true)
        Compat.SendAddonMessage(Relay.PREFIX, said, "CHANNEL", index, "BULK")
    end
    for _, part in ipairs(parts) do
        local msg = Relay.Encode(item.author, part)
        if msg then
            Compat.SendAddonMessage(Relay.PREFIX, msg, "CHANNEL", index, "BULK")
            sent = true
        end
    end
    if sent then
        self._minute.n = self._minute.n + 1
        self.stats.relayed = self.stats.relayed + 1
        self:Arrived(item.id, item.who, firstText or item.text, "relay", t)
    end
    return sent
end

-- A relay heard on one of our channels (CHAT_MSG_ADDON), from `sender`.
function Relay:OnAddon(msg, sender, localID, base)
    local Link = GuildOS.AllianceLink
    if not Link or type(sender) ~= "string" then return end
    for id, target in pairs(self.targets) do
        local index = target.index()
        if (index and localID == index) or target.isChannel(base) then
            local named, class = Relay.DecodeClass(msg)
            if named then
                if not Link.IsMe(sender) then
                    self:ClassTold(id, Link.Speaker(named), true)
                    if Link.LearnClass and not Link.IsMe(named) then Link.LearnClass(Link.Speaker(named), class, true) end
                end
                return
            end
            local author, line = Relay.Decode(msg)
            -- Never the relaying client as its own speaker, and never ours: our own client heard nothing to carry.
            if not author or Link.IsMe(sender) or Link.Speaker(author):lower() == Link.Speaker(sender):lower() then
                return
            end
            self.stats.heard = self.stats.heard + 1
            local _, _, text = Link.Decode(line)
            local who = Link.Speaker(author)
            if not self:Arrived(id, who, text or line, "relay") then
                self.stats.twice = self.stats.twice + 1
                return
            end
            -- Our own guild's line, carried by a guildmate: nothing to draw (the game drew our /g), only "carried".
            if Link.IsMe(author) then return end
            target.deliver(author, line)
            return
        end
    end
end

-- For /gos ally status.
function Relay:StatusLine()
    local s = self.stats
    return string.format("relay: offered %d · carried %d · already carried %d · heard %d (twice %d) · held %d%s",
        s.offered, s.relayed, s.skipped, s.heard, s.twice, s.refused,
        GuildOS.Compat.ChannelAddonOK() and "" or " · off: the channel takes no addon message here")
end

function Relay:Initialize()
    pcall(GuildOS.Compat.RegisterAddonPrefix, Relay.PREFIX)
    local f = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_GUILD")
    GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_ADDON")
    f:SetScript("OnEvent", function(_, event, ...)
        if event == "CHAT_MSG_GUILD" then
            local text, author = ...
            GuildOS:SafeCall(Relay.OnGuildLine, Relay, text, author, (select(12, ...)))
        else
            local prefix, msg, channel, sender, target, _, localID, channelName = ...
            if prefix ~= Relay.PREFIX or channel ~= "CHANNEL" then return end
            if GuildOS.Compat.IsSecret(msg, sender, target, localID, channelName) then return end
            local base = type(channelName) == "string" and channelName ~= "" and channelName
                or (type(target) == "string" and (target:match("^%d+%.%s*(.+)$") or target)) or nil
            GuildOS:SafeCall(Relay.OnAddon, Relay, msg, sender, localID, base)
        end
    end)
end
