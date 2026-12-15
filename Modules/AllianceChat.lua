----------------------------------------------------------------------
-- Guild OS - The alliance room
--
-- The social half of the alliance code (Modules/AllianceLink.lua): the room is
-- the hidden, passworded channel the code names (AllianceLink.ChannelNameFor), whose lines
-- AllianceLink decodes and hands here, each with the speaker's guild. This
-- module keeps the player in the channel (a watchdog), keeps the feed the
-- Salão shows, and the player's switches, the shared /g among them.
--
-- Sending is only ever inside a key press (a button click, an EditBox Enter):
-- the game lets an addon speak on a channel at no other moment.
--
-- HONEST LIMIT, surfaced in the UI: the key is readable by every member of
-- every guild in the alliance. Nothing sensitive belongs here.
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local AllianceChat = {}
GuildOS.AllianceChat = AllianceChat
local L = GuildOS.L

AllianceChat.DEFAULTS = {
    chat        = true,   -- auto-join the channel
    tags        = true,   -- the allied guild's tag on a whisper from one of its members
    history     = true,   -- keep a rolling log in SavedVariables
    system      = true,   -- alliance events in the feed, not just conversation
    guildBridge = true,   -- the shared /g: the allied guilds' /g in our guild chat (issue #344)
    chatFrame   = 0,      -- the chat window it is drawn in: 0 every one that shows /g, else that window (#540)
    guildTag    = "full", -- the guild's name in front of an allied or family /g line: "full", "short" or "off" (#589)
}

-- Capped on purpose: this is plain text on the player's disk, and an
-- unbounded log would grow the SavedVariables file forever.
AllianceChat.MAX_LOG = 200

local function accentHex()
    local c = GuildOS.Colors and GuildOS.Colors.accent
    if not c or not c.r then
        return "ffd700"
    end
    return string.format("%02x%02x%02x",
        math.floor(c.r * 255), math.floor(c.g * 255), math.floor(c.b * 255))
end

----------------------------------------------------------------------
-- Pure: the guild tag prefix. Kept separate from the filter so it is testable
-- without a live chat frame.
----------------------------------------------------------------------
function AllianceChat.Decorate(text, _sender, guild)
    local msg = tostring(text or "")
    local tag = (guild and guild ~= "" and guild) or L["unknown guild"]
    return "|cff" .. accentHex() .. "[" .. tag .. "]|r " .. msg
end

----------------------------------------------------------------------
-- Channel membership
----------------------------------------------------------------------
function AllianceChat:ChannelName()
    local link = GuildOS.AllianceLink
    return (link and link:Active()) and link:ChannelName() or nil
end

function AllianceChat:IsConnected()
    local name = self:ChannelName()
    if not name or not GetChannelName then
        return false
    end
    return (GetChannelName(name) or 0) > 0
end

-- Where the room stands, for the screens (#449): "none" (no alliance), "off" (the player turned the room off),
-- "joined", "failed" (the server refused the channel, or never answered: the second value is AllianceLink's
-- { name, reason }), or "joining".
function AllianceChat:State()
    local link = GuildOS.AllianceLink
    if not (link and link:Active()) then return "none" end
    if not self:Prefs().chat then return "off" end
    if self:IsConnected() then return "joined" end
    local err = link:JoinError()
    if err then return "failed", err end
    return "joining"
end

function AllianceChat:Prefs()
    GuildOS.db.alliancePrefs = GuildOS.db.alliancePrefs or {}
    for k, v in pairs(self.DEFAULTS) do
        if GuildOS.db.alliancePrefs[k] == nil then
            GuildOS.db.alliancePrefs[k] = v
        end
    end
    return GuildOS.db.alliancePrefs
end

-- The guild's name in front of an allied or family /g line (#589): the whole name, a short code or nothing.
AllianceChat.GUILD_TAGS = { "full", "short", "off" }

-- Pure. A guild's short code: the initials of its words ("Filhos da Horda" → "FdH"), or the first four letters of
-- a one-word name ("Netos" → "Neto"). Letters are whole UTF-8 characters, so a Cyrillic or CJK name is never cut
-- in the middle of one. At most five; an empty name gives "".
local CHAR = "[%z\1-\127\194-\244][\128-\191]*"
function AllianceChat.ShortTag(name)
    name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return "" end
    local words = {}
    for w in name:gmatch("[^%s%-_]+") do words[#words + 1] = w end
    local out = {}
    if #words >= 2 then
        for _, w in ipairs(words) do
            out[#out + 1] = w:match(CHAR)
            if #out == 5 then break end
        end
    else
        for c in name:gmatch(CHAR) do
            out[#out + 1] = c
            if #out == 4 then break end
        end
    end
    return table.concat(out)
end

-- The guild's tag as the player chose to see it; nil when they chose none.
function AllianceChat:TagFor(guild)
    local style = self:Prefs().guildTag
    if style == "off" then return nil end
    guild = tostring(guild or "")
    if style == "short" then
        local short = AllianceChat.ShortTag(guild)
        return short ~= "" and short or guild
    end
    return guild
end

-- The next choice after the one in force: full, short, off, full again.
function AllianceChat:NextGuildTag()
    local cur = self:Prefs().guildTag
    local nextOne = "full"
    for i, v in ipairs(self.GUILD_TAGS) do
        if v == cur then nextOne = self.GUILD_TAGS[i % #self.GUILD_TAGS + 1] end
    end
    self:Prefs().guildTag = nextOne
    return nextOne
end

-- What the choice reads as on its button.
function AllianceChat:GuildTagLabel()
    local style = self:Prefs().guildTag
    if style == "short" then return L["Guild name on allied /g: short code"] end
    if style == "off" then return L["Guild name on allied /g: hidden"] end
    return L["Guild name on allied /g: full name"]
end

----------------------------------------------------------------------
-- Where each chat shows, per character (issue #618, decided by the maintainer on 2026-12-15)
--
-- Two chats: the family's ("family") and the alliance's ("alliance"). By default both show with /g, each line tagged
-- with where it came from ([Family], or the alliance's tag) and the guild as the player chose (#589). Each player
-- sends each chat to another chat window (one of theirs, or a new one) or hides it. Local to the player and to the
-- character: GuildOSDB.chatRoutes[character] = { family = route, alliance = route }, a route being "guild", "off"
-- or a chat window's number (with Chattynator, its window's).
-- What a character had before is kept: the alliance's /g hidden (prefs.guildBridge) or the family's
-- (Family:Bridge) reads "off", a window picked for both (prefs.chatFrame) that window.
----------------------------------------------------------------------
AllianceChat.CHATS = { "family", "alliance" }

local function charKey()
    return GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName() or "?", GetRealmName and GetRealmName())
end

-- Pure. A route as kept, held to its shape: "guild", "off" or a whole window number from 1 to `max`; nil otherwise.
function AllianceChat.ReadRoute(v, max)
    if v == "guild" or v == "off" then return v end
    local n = tonumber(v)
    if n and n == math.floor(n) and n >= 1 and n <= (max or 10) then return n end
    return nil
end

function AllianceChat:_Routes()
    local r, k
    if type(GuildOSDB) == "table" then
        GuildOSDB.chatRoutes = type(GuildOSDB.chatRoutes) == "table" and GuildOSDB.chatRoutes or {}
        k = charKey()
        r = GuildOSDB.chatRoutes[k]
        if type(r) ~= "table" then r = self._looseRoutes end
    else
        -- No account table yet (the first instant of a login, a test): kept here until there is one.
        r = self._looseRoutes
    end
    if type(r) ~= "table" then
        -- First read on this character: what it chose before #618 stands.
        r = {}
        local p = GuildOS.db and GuildOS.db.alliancePrefs
        local old = p and tonumber(p.chatFrame) or 0
        local picked = old >= 1 and old or nil
        r.alliance = (p and p.guildBridge == false) and "off" or picked or "guild"
        local fp = GuildOS.db and GuildOS.db.familyPrefs
        r.family = (type(fp) == "table" and fp.bridge == false) and "off" or picked or "guild"
    end
    if k then
        GuildOSDB.chatRoutes[k] = r
        self._looseRoutes = nil
    else
        self._looseRoutes = r
    end
    return r
end

-- Where `chat` ("family" or "alliance") shows for this character: "guild", "off" or a window's number.
function AllianceChat:Route(chat)
    local r = self:_Routes()
    return (r and AllianceChat.ReadRoute(r[chat], AllianceChat.MaxWindows())) or "guild"
end

function AllianceChat:SetRoute(chat, v)
    local r = self:_Routes()
    if not r or (chat ~= "family" and chat ~= "alliance") then return nil end
    r[chat] = AllianceChat.ReadRoute(v, AllianceChat.MaxWindows()) or "guild"
    -- The pre-#618 switch kept in step, for a character that reads it before its route exists.
    if chat == "alliance" and GuildOS.db then self:Prefs().guildBridge = r[chat] ~= "off" end
    return r[chat]
end

-- The windows a route may name: Chattynator's when it draws the chat, the game's otherwise.
function AllianceChat.MaxWindows()
    local Link = GuildOS.AllianceLink
    local ui = Link and Link.ChatUI and Link.ChatUI()
    if ui and ui.only == "default" then
        local w = Link.ChattyWindows()
        if type(w) == "table" and #w > 0 then return #w end
    end
    return NUM_CHAT_WINDOWS or 10
end

-- The game's chat windows a route may pick in turn: the open ones (the first is always open). Chattynator's all.
function AllianceChat.Windows()
    local out = {}
    local Link = GuildOS.AllianceLink
    local ui = Link and Link.ChatUI and Link.ChatUI()
    for i = 1, AllianceChat.MaxWindows() do
        local open = true
        if not (ui and ui.only == "default") and i > 1 and type(FCF_IsChatWindowIndexActive) == "function" then
            local ok, yes = pcall(FCF_IsChatWindowIndexActive, i)
            open = not ok or (yes and true or false)
        end
        if open then out[#out + 1] = i end
    end
    return out
end

-- The next route after the one in force: with /g, each open window in turn, hidden, with /g again. `back`: the one
-- before (the button's right click).
function AllianceChat:NextRoute(chat, back)
    local cur = self:Route(chat)
    local order = { "guild" }
    for _, i in ipairs(AllianceChat.Windows()) do order[#order + 1] = i end
    order[#order + 1] = "off"
    local nextOne = back and "off" or "guild"
    for i, v in ipairs(order) do
        if v == cur then nextOne = order[back and ((i - 2) % #order + 1) or (i % #order + 1)] end
    end
    return self:SetRoute(chat, nextOne)
end

-- A route button (Salão › Alliance › Manage, Settings › Chat): a click moves on, a right click goes back, its tooltip
-- says the order. `after` runs once the route changed.
function AllianceChat.WireRouteButton(btn, chat, after)
    if btn.RegisterForClicks then btn:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    btn:SetScript("OnClick", function(_, mouse)
        AllianceChat:NextRoute(chat, mouse == "RightButton")
        if after then after() end
    end)
    local UI = GuildOS.UI
    if UI and UI.AddTooltip then
        UI:AddTooltip(btn, chat == "family" and L["Family chat"] or L["Alliance chat"],
            { L["Click: with /g, then each open chat window, then hidden. Right-click goes back."] })
    end
end

-- A window's name as the player sees it ("General", "Guild", one they named), or nil.
function AllianceChat.WindowName(n)
    local Link = GuildOS.AllianceLink
    local ui = Link and Link.ChatUI and Link.ChatUI()
    if ui and ui.only == "default" then return nil end
    if type(GetChatWindowInfo) ~= "function" then return nil end
    local ok, name = pcall(GetChatWindowInfo, n)
    if ok and type(name) == "string" and name ~= "" and not GuildOS.Compat.IsSecret(name) then return name end
    return nil
end

-- What a route reads as on its button and in /gos ally status.
function AllianceChat:RouteLabel(chat)
    local route = self:Route(chat)
    local head = chat == "family" and L["Family chat"] or L["Alliance chat"]
    local where
    if route == "off" then
        where = L["hidden"]
    elseif route == "guild" then
        where = L["with /g"]
    else
        local name = AllianceChat.WindowName(route)
        where = name and string.format(L["chat window %d (%s)"], route, name) or string.format(L["chat window %d"], route)
    end
    return head .. ": " .. where
end

-- A new chat window of the game, named for `chat`, and `chat` sent to it. The window's number, or nil and why (in
-- combat, a chat addon that draws its own windows, or no room for another window).
function AllianceChat:NewWindowFor(chat)
    local Link = GuildOS.AllianceLink
    local ui = Link and Link.ChatUI and Link.ChatUI()
    if ui then return nil, string.format(L["Create the tab in %s, then pick it here."], ui.name) end
    if GuildOS.Compat.InCombat and GuildOS.Compat.InCombat() then return nil, L["Not in combat."] end
    if type(FCF_OpenNewWindow) ~= "function" then return nil, L["This client cannot open a chat window from an addon."] end
    local name = chat == "family" and L["Family"] or L["Alliance"]
    local ok, frame = pcall(FCF_OpenNewWindow, name)
    local id = ok and type(frame) == "table" and frame.GetID and frame:GetID() or nil
    if not id then
        -- Older clients return nothing: the window just opened is the one with that name.
        for i = 1, NUM_CHAT_WINDOWS or 10 do
            if AllianceChat.WindowName(i) == name then id = i end
        end
    end
    if not id then return nil, L["No room for another chat window."] end
    self:SetRoute(chat, id)
    return id
end

-- Shown or hidden, keeping the window it goes to (the room's button and /gos ally gchat).
function AllianceChat:SetShown(chat, on)
    local cur = self:Route(chat)
    if not on then return self:SetRoute(chat, "off") end
    return self:SetRoute(chat, cur == "off" and "guild" or cur)
end

-- The chat window the allied and family /g is drawn in (#540, AllianceLink.DrawGuildLine): 0 automatic, else 1 to
-- NUM_CHAT_WINDOWS. Set to `n`; anything else (nil, "auto", out of range) is automatic.
function AllianceChat:SetChatFrame(n)
    n = tonumber(n)
    if not n or n < 1 or n > (NUM_CHAT_WINDOWS or 10) or n ~= math.floor(n) then n = 0 end
    self:Prefs().chatFrame = n
    -- Since #618 each chat has its own route: /gos ally gframe sends both to the window (or back to /g).
    for _, chat in ipairs(AllianceChat.CHATS) do
        if self:Route(chat) ~= "off" then self:SetRoute(chat, n >= 1 and n or "guild") end
    end
    return n
end

-- The next choice after the one in force: automatic, then each window in turn, then automatic again.
function AllianceChat:NextChatFrame()
    local n = tonumber(self:Prefs().chatFrame) or 0
    return self:SetChatFrame(n + 1)
end

-- What the choice reads as on a button and in /gos ally gframe.
function AllianceChat:ChatFrameLabel()
    local n = tonumber(self:Prefs().chatFrame) or 0
    if n < 1 then return L["Allied /g window: automatic"] end
    return string.format(L["Allied /g window: chat %d"], n)
end

-- Seconds between watchdog checks. GetChannelName is a trivial call, so this
-- is cheap enough to run forever.
AllianceChat.JOIN_RETRY = 20
AllianceChat.UI_GAP = 5   -- seconds between two looks from CHANNEL_UI_UPDATE

-- Idempotent, and the ONLY thing that joins. Being out of the alliance channel
-- is never an acceptable resting state: the chat system is not ready for a
-- while after a reload, so this keeps running instead of giving up. It stops
-- joining when the player turned the room off, and while the server refuses
-- the channel (AllianceLink:Refused: a wrong key, a ban, a bad name, too many
-- channels) until the code changes or the player types /gos ally join. A try
-- is at most one every AllianceLink.JOIN_GAP.
function AllianceChat:EnsureJoined()
    if not GuildOS.db or not GuildOS.db.alliancePrefs then
        return false
    end
    self:_LeaveLegacy()
    local link = GuildOS.AllianceLink
    if link then
        link:SyncSite()
        link:LeaveStale()   -- a channel of an alliance that ended, or of an old key, goes even with the room off
        link:LeaveUnhashed()   -- and the channel as 1.27 to 1.43 named it (GOSA .. TAG), once per character
        -- The old key's channel (specs/156 §4) goes too with no alliance or the room off.
        if not (link:Active() and self:Prefs().chat) then link.KeepListening("allianceLinkPrevJoined", nil) end
    end
    if not self:Prefs().chat then
        return false
    end
    if link and link:Active() then
        return link:EnsureJoined()
    end
    return false
end

-- The old pact's public channel (GOS<TAG>) is the client's saved channel, and
-- nothing reads it any more (audit #448). Its name was kept when the pact's data
-- was cleared (Core/Core.lua ResolveGuildDB) and stays: the guild's db is shared by
-- the account's characters and each one is in the channel on its own, so each
-- leaves it once (allianceLeftBy, per character). Never the hidden channel in
-- force: an old pact's name can meet the code's (GOS .. "A..." against GOSA .. TAG .. hash).
function AllianceChat:_LeaveLegacy()
    local db = GuildOS.db
    local old = db and db.allianceLeaveChannel
    if type(old) ~= "string" or not GetChannelName then
        return
    end
    local link = GuildOS.AllianceLink
    if old:lower() == ((link and link:ChannelName()) or ""):lower() then
        return
    end
    local me = GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName() or "?", GetRealmName())
    db.allianceLeftBy = type(db.allianceLeftBy) == "table" and db.allianceLeftBy or {}
    if db.allianceLeftBy[me] then
        return
    end
    if (GetChannelName(old) or 0) > 0 then
        GuildOS.Compat.LeaveChannel(old)
        db.allianceLeftBy[me] = true
    end
end

function AllianceChat:Join()
    return self:EnsureJoined()
end

function AllianceChat:Leave()
    local name = self:ChannelName()
    -- A join still held for the game's channels (#494) does not come after the player turned the room off.
    if GuildOS.CancelChannelJoin then GuildOS:CancelChannelJoin(name, "alliance") end
    if name and LeaveChannelByName then
        LeaveChannelByName(name)
    end
end

function AllianceChat:SetEnabled(on)
    self:Prefs().chat = on and true or false
    if on then
        -- The player's own switch is a fresh ask: past a refusal and the wait between two joins.
        local link = GuildOS.AllianceLink
        if link and link.Rejoin then link:Rejoin() end
        self:Join()
    else
        self:Leave()
    end
end

----------------------------------------------------------------------
-- The feed: conversation and alliance events on one timeline.
--
-- Capture rides a dedicated event frame, NOT the display filter, because a
-- filter runs once per chat frame showing the channel: a player with the
-- channel in two tabs would log every line twice.
----------------------------------------------------------------------
AllianceChat.unread = 0
AllianceChat.listeners = {}

function AllianceChat:Log()
    GuildOS.db.allianceChatLog = GuildOS.db.allianceChatLog or {}
    return GuildOS.db.allianceChatLog
end

function AllianceChat:OnRefresh(fn)
    if type(fn) == "function" then
        self.listeners[#self.listeners + 1] = fn
    end
end

function AllianceChat:_Notify()
    for _, fn in ipairs(self.listeners) do
        pcall(fn)
    end
end

function AllianceChat:Push(entry)
    if not self:Prefs().history then
        return
    end
    local log = self:Log()
    log[#log + 1] = entry
    while #log > self.MAX_LOG do
        table.remove(log, 1)
    end
    self.unread = self.unread + 1
    self:_Notify()
end

-- An alliance event, rendered inline with the conversation. `kind` is "info"
-- (something happened) or "warn" (something wants a decision).
function AllianceChat:AddSystem(text, kind)
    if not self:Prefs().system then
        return
    end
    local clean = GuildOS:SanitizeUserText(text, 180)
    if clean == "" then
        return
    end
    self:Push({ t = GetServerTime(), m = clean, sys = kind or "info" })
end

----------------------------------------------------------------------
-- Hiding a message.
--
-- Honest about what this is: the message was already delivered by the server.
-- This removes it from the Guild OS feed of this guild's members, after the
-- fact: an officer's hide reaches the guild over SyncService ("allyhide").
--
-- Matched on speaker plus text rather than an id, because there is no id: each
-- client stamps its own arrival time, so any hash including the timestamp
-- would differ between clients. The failure mode of matching on text is that
-- an identical line from the same person also goes, which is harmless.
----------------------------------------------------------------------
AllianceChat.MAX_HIDDEN = 50

function AllianceChat:HiddenStore()
    GuildOS.db.allianceHidden = GuildOS.db.allianceHidden or {}
    return GuildOS.db.allianceHidden
end

-- Pure. The lookup the renderer uses, built from every guild's hide list.
function AllianceChat.BuildHiddenSet(lists)
    local set = {}
    if type(lists) ~= "table" then
        return set
    end
    for _, list in ipairs(lists) do
        if type(list) == "table" then
            for _, h in ipairs(list) do
                if type(h) == "table" and h.n and h.m then
                    set[tostring(h.n):lower() .. "\0" .. tostring(h.m)] = true
                end
            end
        end
    end
    return set
end

function AllianceChat.HiddenKey(name, text)
    return tostring(name or ""):lower() .. "\0" .. tostring(text or "")
end

-- Every line this guild's officers hid.
function AllianceChat:HiddenSet()
    return AllianceChat.BuildHiddenSet({ self:HiddenStore() })
end

function AllianceChat:HideMessage(name, text)
    local ally = GuildOS.Alliance
    if not ally or not ally:CanAdminister() then
        return false, L["Only officers can do that."]
    end
    local clean = GuildOS:SanitizeChatLine(text, 255)
    if clean == "" or not name then
        return false
    end
    local store = self:HiddenStore()
    for _, h in ipairs(store) do
        if h.n == name and h.m == clean then
            return true   -- already hidden
        end
    end
    store[#store + 1] = { n = name, m = clean, ts = GetServerTime() }
    while #store > self.MAX_HIDDEN do
        table.remove(store, 1)
    end
    if GuildOS.SyncService then
        GuildOS.SyncService:Publish("allyhide", "add", { n = name, m = clean })
    end
    self:_Notify()
    return true
end

function AllianceChat:OnHideSync(env)
    local d = env and env.data
    if type(d) ~= "table" or not d.n or not d.m then
        return
    end
    local store = self:HiddenStore()
    for _, h in ipairs(store) do
        if h.n == d.n and h.m == d.m then
            return
        end
    end
    store[#store + 1] = { n = d.n, m = GuildOS:SanitizeChatLine(d.m, 255), ts = GetServerTime() }
    while #store > self.MAX_HIDDEN do
        table.remove(store, 1)
    end
    self:_Notify()
end

function AllianceChat:Clear()
    GuildOS.db.allianceChatLog = {}
    self.unread = 0
    self:_Notify()
end

function AllianceChat:MarkRead()
    self.unread = 0
end

-- Seconds within which further lines from the same speaker fold into the
-- block above instead of repeating the header.
AllianceChat.GROUP_WINDOW = 300

-- Pure. Fold a flat log into render blocks. A block is one speaker talking
-- without interruption inside the window; a system line always stands alone
-- and always breaks the run, because "X entered the alliance" appearing under
-- somebody's name would read as if they said it.
function AllianceChat.GroupLog(log, window)
    local out = {}
    if type(log) ~= "table" then
        return out
    end
    window = tonumber(window) or AllianceChat.GROUP_WINDOW
    local last

    for _, e in ipairs(log) do
        if e.sys then
            out[#out + 1] = { sys = e.sys, t = e.t, lines = { e.m or "" } }
            last = nil
        else
            local sameRun = last
                and last.name == e.n
                and last.guild == e.g
                and ((tonumber(e.t) or 0) - (tonumber(last.lastT) or 0)) <= window
            if sameRun then
                last.lines[#last.lines + 1] = e.m or ""
                last.lastT = e.t
            else
                last = {
                    name = e.n, guild = e.g, t = e.t, lastT = e.t, lines = { e.m or "" },
                }
                out[#out + 1] = last
            end
        end
    end
    return out
end

-- Send to the alliance channel. Only ever called from a button click or an
-- EditBox Enter, which ARE hardware events, so the CHANNEL restriction noted
-- in Modules/RecruitmentSystem.lua does not apply here.
function AllianceChat:Send(text)
    -- An item link goes through whole, as /g takes it (#449).
    local clean = GuildOS:SanitizeChatLine(text, 240)
    if clean == "" then
        return false
    end
    -- On the hidden channel the room's lines are framed like /g's (issue #348),
    -- and nothing prints them but the feed, so ours goes in here.
    local link = GuildOS.AllianceLink
    if not (link and link:Active()) or not link:Say("A", clean) then
        return false
    end
    local ally = GuildOS.Alliance
    self:PushLine(GuildOS.Compat.PlayerName(), ally and ally:MyGuildName(), clean)
    return true
end

-- A line of the room, already decoded (Modules/AllianceLink.lua, issue #348).
function AllianceChat:PushLine(name, guild, text)
    self:Push({ t = GetServerTime(), n = name, g = guild, m = GuildOS:SanitizeChatLine(text, 255) })
end

----------------------------------------------------------------------
-- A whisper from a member of an allied guild carries its tag: knowing a
-- stranger is from an allied guild is exactly the moment you need it. A chat
-- filter, so the author link is never rewritten (only a prefix is added).
----------------------------------------------------------------------
function AllianceChat:_MakeWhisperFilter()
    return function(_, _, msg, author, ...)
        if not GuildOS.db or not GuildOS.db.alliancePrefs or not GuildOS.db.alliancePrefs.tags then
            return false
        end
        local ally = GuildOS.Alliance
        local guild = ally and ally:GuildOfMember(author)
        if not guild then
            return false
        end
        return false, AllianceChat.Decorate(msg, author, guild), author, ...
    end
end

----------------------------------------------------------------------
-- Lifecycle
----------------------------------------------------------------------
function AllianceChat:Initialize()
    self:Prefs()
    self:_RegisterTests()

    if GuildOS.SyncService then
        GuildOS.SyncService:On("allyhide", function(env) AllianceChat:OnHideSync(env) end)
    end
    if ChatFrame_AddMessageEventFilter then
        ChatFrame_AddMessageEventFilter("CHAT_MSG_WHISPER", self:_MakeWhisperFilter())
    end

    -- Channels are not available the instant the world loads, so join on a
    -- delay, staggered; the watchdog below is what actually guarantees it.
    local f = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(f, "PLAYER_ENTERING_WORLD")
    -- Fires whenever the channel list changes, which after a reload is exactly
    -- the moment joining starts working.
    GuildOS.Compat.RegisterEvent(f, "CHANNEL_UI_UPDATE")
    f:SetScript("OnEvent", function(_, event)
        if event == "CHANNEL_UI_UPDATE" then
            -- It fires in bursts (every join, leave and number change): one look every UI_GAP.
            if GuildOS.Coalesce then
                GuildOS:Coalesce("allychat.join", AllianceChat.UI_GAP, function()
                    GuildOS:SafeCall(AllianceChat.EnsureJoined, AllianceChat)
                end)
            else
                AllianceChat:EnsureJoined()
            end
            return
        end
        for _, delay in ipairs({ 3, 8, 15, 30 }) do
            GuildOS.Compat.After(delay, function() AllianceChat:EnsureJoined() end)
        end
    end)

    if GuildOS.Compat and GuildOS.Compat.NewTicker then
        GuildOS.Compat.NewTicker(self.JOIN_RETRY, function()
            AllianceChat:EnsureJoined()
        end)
    end
end

----------------------------------------------------------------------
-- Self tests (run with /gos selftest)
----------------------------------------------------------------------
function AllianceChat:_RegisterTests()
    if not GuildOS.SelfTest then
        return
    end

    GuildOS.SelfTest:Register("alliancechat.group_log", function()
        local G = AllianceChat.GroupLog
        local log = {
            { t = 100, n = "Ann", g = "GA", m = "oi" },
            { t = 120, n = "Ann", g = "GA", m = "alguem de kara" },   -- folds in
            { t = 130, n = "Bob", g = "GB", m = "eu vou" },           -- new speaker
            { t = 140, n = "Ann", g = "GA", m = "fechou" },           -- Ann again, new block
            { t = 150, sys = "info", m = "GC entrou" },
            { t = 160, n = "Ann", g = "GA", m = "bora" },
        }
        local out = G(log, 300)
        if #out ~= 5 then return false, "expected 5 blocks, got " .. #out end
        if #out[1].lines ~= 2 then return false, "same speaker in window must fold" end
        if out[1].lines[2] ~= "alguem de kara" then return false, "folded text lost" end
        if out[2].name ~= "Bob" then return false, "speaker change must break the run" end
        if out[3].name ~= "Ann" or #out[3].lines ~= 1 then return false, "return after Bob" end
        if out[4].sys ~= "info" then return false, "system line must stand alone" end
        -- A system line breaks the run even for the same speaker either side.
        if out[5].name ~= "Ann" or #out[5].lines ~= 1 then
            return false, "system line must break the run"
        end

        -- Outside the window the same speaker starts a fresh block.
        local far = G({
            { t = 100, n = "Ann", g = "GA", m = "a" },
            { t = 500, n = "Ann", g = "GA", m = "b" },
        }, 300)
        if #far ~= 2 then return false, "window not enforced" end

        -- Same name in a DIFFERENT guild is a different person.
        local twins = G({
            { t = 100, n = "Ann", g = "GA", m = "a" },
            { t = 110, n = "Ann", g = "GB", m = "b" },
        }, 300)
        if #twins ~= 2 then return false, "guild change must break the run" end

        if #G(nil, 300) ~= 0 then return false, "nil must not error" end
        return true
    end)

    GuildOS.SelfTest:Register("alliancechat.decorate", function()
        local out = AllianceChat.Decorate("hello", "Ann", "Guild B")
        if not out:find("Guild B", 1, true) then return false, "guild tag missing" end
        if not out:find("hello", 1, true) then return false, "message lost" end
        if not out:find("|r", 1, true) then return false, "colour never closed" end
        if not AllianceChat.Decorate("hi", "Ann", nil):find("|cff", 1, true) then
            return false, "unknown guild must still render"
        end
        if AllianceChat.Decorate(nil, nil, nil) == nil then return false, "nil must not error" end
        return true
    end)
end
