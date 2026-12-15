----------------------------------------------------------------------
-- Guild OS - Recruitment System
-- Automatic recruitment messages + right-click guild invite
-- Only officers (rank index <= 1) or configurable rank can use this
----------------------------------------------------------------------
local C_Timer = GuildOS.Timer or C_Timer   -- timed by /gos debug spikes (Core/Core.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local Recruitment = {}
GuildOS.Recruitment = Recruitment
local L = GuildOS.L

-- This game's classes (used by UI and broadcast): nine, thirteen on retail.
Recruitment.CLASSES = GuildOS.Client.classes

-- Defaults
Recruitment.DEFAULT_SETTINGS = {
    enabled = false,
    interval = 120,           -- seconds between messages
    message = "",             -- recruitment message text
    channels = {},            -- list of channel names to post to (e.g. {"LookingForGroup", "Trade"})
    minRankIndex = 2,         -- max rank index allowed (0 = GM, 1 = first officer, 2 = second officer, etc.)
    welcomeEnabled = true,
    welcomeMessage = "",      -- auto-filled on init
    discord = "",
}

-- Auto-invite defaults (merged into db.recruitment.autoInvite on Initialize).
Recruitment.AUTOINVITE_DEFAULTS = {
    enabled     = false,
    keyword     = "ginv",
    minLevel    = 0,
    classes     = {},        -- set: { WARRIOR = true, ... }; empty = any class
    cooldownSec = 300,
    whoFallback = "skip",    -- "skip" (fail-safe) or "invite" when /who can't confirm
}

Recruitment.ticker       = nil   -- officer auto-send ticker
Recruitment.memberTicker = nil   -- member opt-in auto-send ticker
Recruitment.lastSend     = 0

-- Content policy for the auto-post (T2 hardening). These cap the rate and the
-- volume of what a member can be made to post under their own name, so a forged
-- or aggressive config cannot spam them into a Blizzard silence.
Recruitment.SEND_MIN_GAP     = 30   -- min seconds between two sends from this client
Recruitment.AUTO_SESSION_CAP = 40   -- max AUTO popups per session before self-pausing
Recruitment.MSG_MAX          = 255  -- SendChatMessage byte cap; the consent popup previews the SAME
                                    -- length that is sent, so what the member sees is what posts

----------------------------------------------------------------------
-- Auto-invite: pure helpers (deterministic; unit-tested via /gos selftest)
----------------------------------------------------------------------
function Recruitment:_MatchKeyword(msg, keyword)
    local m = strtrim(msg or ""):lower()
    local k = (keyword or ""):lower()
    if k == "" then return false end
    return m == k or m:sub(1, #k + 1) == (k .. " ")
end

function Recruitment:_OnInviteCooldown(name, now, store)
    store = store or self._inviteCd or {}
    local exp = store[name]
    return exp ~= nil and exp > (now or 0)
end

function Recruitment:_MarkInvited(name, now, cooldownSec, store)
    store = store or self._inviteCd
    if not store then self._inviteCd = {}; store = self._inviteCd end
    store[name] = (now or 0) + (cooldownSec or 300)
end

function Recruitment:_PassesFilters(info, cfg)
    if not info then return false end
    if (cfg.minLevel or 0) > 0 and (info.level or 0) < cfg.minLevel then return false end
    if cfg.classes and next(cfg.classes) ~= nil then
        if not cfg.classes[info.class] then return false end
    end
    return true
end

----------------------------------------------------------------------
-- Settings, one door for the slash commands and the Recruitment screen (issue #59), so both
-- hold the same rules. Each takes the table it writes and returns what it stored, or nil/false.
----------------------------------------------------------------------
Recruitment.KEYWORD_MAX = 20

-- A keyword is one word, lowercase: the whisper is matched on its first word.
function Recruitment:SetAutoInviteKeyword(cfg, word)
    local kw = strtrim(tostring(word or "")):lower():match("^(%S+)")
    if not kw or #kw > self.KEYWORD_MAX then return nil end
    cfg.keyword = kw
    return kw
end

-- 0 means any level; nothing above the game's cap.
function Recruitment:SetAutoInviteMinLevel(cfg, n)
    n = tonumber(n)
    if not n then return nil end
    cfg.minLevel = math.max(0, math.min(GuildOS.Client.maxLevel, math.floor(n)))
    return cfg.minLevel
end

function Recruitment:IsClass(token)
    for _, c in ipairs(self.CLASSES) do
        if c == token then return true end
    end
    return false
end

-- The command used to store whatever was typed: a "MAEG" left in the filter counted as a
-- filter, matched nobody, and showed nowhere, so auto-invite went quiet. Dropped at start.
function Recruitment:_DropUnknownClasses(classes)
    for c in pairs(classes or {}) do
        if not self:IsClass(c) then classes[c] = nil end
    end
end

-- Only a class the game has.
function Recruitment:SetAutoInviteClass(cfg, class, on)
    class = tostring(class or ""):upper()
    if not self:IsClass(class) then return false end
    cfg.classes[class] = on and true or nil
    return true
end

-- What to do when /who cannot confirm the player's level or class.
function Recruitment:SetAutoInviteFallback(cfg, mode)
    if mode ~= "skip" and mode ~= "invite" then return false end
    cfg.whoFallback = mode
    return true
end

-- A recruitment channel is listed once, whatever the case.
-- The preset channels as each client names them: the game's own ChatChannels table
-- (Anniversary 2.5.6 and Forever 1.60.1). The English names were all the addon knew, and
-- GetChannelName("LookingForGroup") is 0 on a French client (issue #112). A zone channel goes by
-- its shortcut ("Commerce" for "Commerce - Hurlevent"), LookingForGroup by its name: they differ
-- only on Forever in Russian. Forever has no GuildRecruitment channel, and its Spanish
-- LookingForGroup is BuscarGrupo. Retail's table (12.1.5.70448) names both as Forever does and has
-- no GuildRecruitment either (issue #177). Only retail is in Italian (`retail`): Commercio and
-- CercaGruppo; Forever's (1.60.1.70450, 70532) and Anniversary's (2.5.6.70006) itIT rows are the
-- English ones (issue #184).
Recruitment.CHANNELS = {
    { enUS = "Trade", deDE = "Handel", esES = "Comercio", esMX = "Comercio", frFR = "Commerce",
      ptBR = "Comércio", ruRU = "Торговля", koKR = "거래", zhCN = "交易", zhTW = "交易",
      retail = { itIT = "Commercio" } },
    { enUS = "LookingForGroup", deDE = "SucheNachGruppe", esES = "BuscandoGrupo", esMX = "BuscarGrupo",
      frFR = "RechercheDeGroupe", ptBR = "ProcurandoGrupo", ruRU = "ПоискСпутников", koKR = "파티찾기",
      zhCN = "寻求组队", zhTW = "尋求組隊", forever = { esES = "BuscarGrupo", ruRU = "Поиск спутников" },
      retail = { itIT = "CercaGruppo" } },
    { enUS = "GuildRecruitment", deDE = "Gildenrekrutierung", esES = "BuscaHermandad", esMX = "BuscaHermandad",
      frFR = "RecrutementDeGuilde", ptBR = "RecrutamentoDeGuilda", ruRU = "Гильдии", koKR = "길드모집",
      zhCN = "公会招募", zhTW = "公會招募", anniversaryOnly = true },
}

local function channelFor(c)
    local loc = GetLocale and GetLocale() or "enUS"
    return (GuildOS.Client.isRetail and c.retail and c.retail[loc])
        or (not GuildOS.Client.isAnniversary and c.forever and c.forever[loc]) or c[loc] or c.enUS
end

-- This client's preset channels, in order.
function Recruitment:PresetChannels()
    local out = {}
    for _, c in ipairs(self.CHANNELS) do
        if GuildOS.Client.isAnniversary or not c.anniversaryOnly then out[#out + 1] = channelFor(c) end
    end
    return out
end

-- This client's name for a preset channel named in any language: saved before, typed, or sent
-- by an officer on a client in another. Any other channel comes back as it is, and so does a
-- preset this game does not have (on Forever a GuildRecruitment is a channel somebody made).
function Recruitment:ChannelName(name)
    local n = tostring(name or ""):lower()
    for _, c in ipairs(self.CHANNELS) do
        if GuildOS.Client.isAnniversary or not c.anniversaryOnly then
            for _, names in ipairs({ c, c.forever or {}, c.retail or {} }) do
                for _, v in pairs(names) do
                    if type(v) == "string" and v:lower() == n then return channelFor(c) end
                end
            end
        end
    end
    return name
end

local function sameChannel(a, b)
    return Recruitment:ChannelName(a):lower() == Recruitment:ChannelName(b):lower()
end

function Recruitment:HasChannel(list, name)
    for _, c in ipairs(list) do
        if sameChannel(c, name) then return true end
    end
    return false
end

-- The channel `saved` names, as this character has it: its name and number, or the name and 0 when it is not
-- joined. The game is asked by name first (a zone channel answers to its shortcut, "Trade"); then the joined
-- channels are read and compared in any case, so a "LookingforGuild" typed by hand finds the "LookingForGuild"
-- the player is in (#449), and a zone channel's full name ("Trade - City") answers to its shortcut too. A preset
-- named in any language is this client's first (ChannelName).
local function baseName(name)
    return (tostring(name):match("^(.-)%s+%-%s+") or tostring(name)):lower()
end
function Recruitment:ResolveChannel(saved)
    local name = self:ChannelName(strtrim(tostring(saved or "")))
    if name == "" then return name, 0 end
    local Compat = GuildOS.Compat
    local want = name:lower()
    local joined = Compat.JoinedChannels and Compat.JoinedChannels() or {}
    local num = Compat.ChannelId(name)
    if num > 0 then
        for _, ch in ipairs(joined) do
            if ch.num == num and ch.name:lower() == want then return ch.name, num end
        end
        return name, num
    end
    for _, ch in ipairs(joined) do
        if ch.name:lower() == want then return ch.name, ch.num end
    end
    for _, ch in ipairs(joined) do
        if baseName(ch.name) == want then return name, ch.num end
    end
    return name, 0
end

function Recruitment:AddChannel(list, name)
    name = strtrim(tostring(name or ""))
    if name == "" or self:HasChannel(list, name) then return false end
    -- Saved as the game names the channel when the player is in it: "lookingforguild" goes in as "LookingForGuild".
    local real, num = self:ResolveChannel(name)
    if num > 0 and real:lower() == self:ChannelName(name):lower() then name = real end
    list[#list + 1] = name
    return true
end

function Recruitment:RemoveChannel(list, name)
    name = strtrim(tostring(name or ""))
    local removed = false
    for i = #list, 1, -1 do
        if sameChannel(list[i], name) then
            table.remove(list, i)
            removed = true
        end
    end
    return removed
end

----------------------------------------------------------------------
-- Recruitment sync: pure trust + rate decisions (deterministic; unit-tested)
----------------------------------------------------------------------

-- Pure trust decision for an incoming recruitment config. Identity comes from
-- the comm ENVELOPE, never the payload body: the config is applied only when it
-- arrives over GUILD, the CLAIMED author (info.updatedBy) is a current officer,
-- and the envelope SENDER is a current guildmate (either the officer's own
-- broadcast, or a member relaying it). Newest content edit wins, so an older
-- stamp is rejected and a relay can never roll the ad back. Kept pure so a self
-- test pins the rule with no comm/db in play.
function Recruitment:_AcceptConfig(channel, claimedAuthorIsOfficer, senderIsGuildmate, incomingAt, curAt)
    if channel ~= "GUILD" then return false end
    if not claimedAuthorIsOfficer then return false end
    if not senderIsGuildmate then return false end
    if curAt and incomingAt < curAt then return false end
    return true
end

-- Min-gap decision for an outgoing send. First send (lastAt nil) is allowed.
function Recruitment:_CanSendNow(lastAt, now, gap)
    if not lastAt then return true end
    return (now - lastAt) >= (gap or 0)
end

----------------------------------------------------------------------
-- Raid icons where the server hides them (issue #64). On WoW: Forever, Trade (and General,
-- LocalDefense, Services) shows "{rt8}" as text while LookingForGroup shows the skull
-- (Compat.ChannelHidesRaidIcons). The copy posted there leaves the codes out.
----------------------------------------------------------------------
-- `{rt1}`..`{rt8}` and the icon words the game knows (ICON_TAG_LIST, localized) come out; a
-- code between two words leaves a space, so "LFM{rt8}Heroic" stays two words. Braces that are
-- no icon stay.
function Recruitment:_StripRaidIcons(msg)
    local words = ICON_TAG_LIST or {}
    local out = tostring(msg or ""):gsub("%b{}", function(tag)
        local t = tag:sub(2, -2):lower()
        if t:match("^rt[1-8]$") or words[t] then return " " end
    end)
    return strtrim((out:gsub("%s%s+", " ")))
end

-- Should the member AUTO ticker keep firing given how many popups it has shown
-- this session? Pure so a self test pins the cap without a live ticker.
function Recruitment:_AutoShouldContinue(popupCount, cap)
    return (popupCount or 0) < (cap or 0)
end

-- Is a name resolvable on the current guild roster? The envelope sender must be
-- a real guildmate for a relayed ad to be trusted. Realm suffix is tolerated.
function Recruitment:_IsGuildmate(fullName)
    if not fullName or not IsInGuild() then return false end
    local short = GuildOS:ShortName(fullName) or fullName   -- Forever's "Ana-Costa" is the roster's "Ana Costa" (#482)
    local n = GetNumGuildMembers() or 0
    for i = 1, n do
        local name = GetGuildRosterInfo(i)
        if name then
            local memberShort = name:match("^([^-]+)") or name
            if memberShort == short then return true end
        end
    end
    return false
end

function Recruitment:_RegisterAutoInviteTests()
    if not GuildOS.SelfTest then return end
    local S = GuildOS.SelfTest
    S:Register("autoinvite.keyword_exact", function()
        if not Recruitment:_MatchKeyword("  GINV ", "ginv") then return false, "exact should match" end
        return true
    end)
    S:Register("autoinvite.keyword_prefix", function()
        if not Recruitment:_MatchKeyword("ginv please", "ginv") then return false, "prefix should match" end
        if Recruitment:_MatchKeyword("ginvite me", "ginv") then return false, "must not match 'ginvite'" end
        return true
    end)
    S:Register("autoinvite.cooldown", function()
        local store = { Bob = 500 }
        if not Recruitment:_OnInviteCooldown("Bob", 400, store) then return false, "should be on cd" end
        if Recruitment:_OnInviteCooldown("Bob", 600, store) then return false, "cd should be over" end
        return true
    end)
    S:Register("autoinvite.filters", function()
        local cfg = { minLevel = 60, classes = { WARRIOR = true } }
        if not Recruitment:_PassesFilters({ level = 70, class = "WARRIOR" }, cfg) then return false, "should pass" end
        if Recruitment:_PassesFilters({ level = 58, class = "WARRIOR" }, cfg) then return false, "level fail" end
        if Recruitment:_PassesFilters({ level = 70, class = "MAGE" }, cfg) then return false, "class fail" end
        return true
    end)
    S:Register("recruit.participation_opt_in", function()
        -- Opt-in (#150): only an explicit true helps; the untouched default (nil) and false stay out.
        if Recruitment:_ParticipatingFrom(nil) then return false, "nil default must not participate" end
        if not Recruitment:_ParticipatingFrom(true) then return false, "true participates" end
        if Recruitment:_ParticipatingFrom(false) then return false, "false stays out" end
        return true
    end)
    S:Register("recruit.accept_config", function()
        local T = 100
        -- Happy path: GUILD + officer author + guildmate sender + newer stamp.
        if not Recruitment:_AcceptConfig("GUILD", true, true, T + 1, T) then return false, "valid should accept" end
        -- First receipt (no current stamp yet) accepts.
        if not Recruitment:_AcceptConfig("GUILD", true, true, T, nil) then return false, "first receipt" end
        -- External whisper injection: non-GUILD channel rejects.
        if Recruitment:_AcceptConfig("WHISPER", true, true, T + 1, T) then return false, "whisper must reject" end
        -- Payload attributed to a non-officer rejects.
        if Recruitment:_AcceptConfig("GUILD", false, true, T + 1, T) then return false, "non-officer author" end
        -- Envelope sender not on the roster rejects.
        if Recruitment:_AcceptConfig("GUILD", true, false, T + 1, T) then return false, "non-guildmate sender" end
        -- Stale stamp rejects (a relay cannot roll the ad back).
        if Recruitment:_AcceptConfig("GUILD", true, true, T - 1, T) then return false, "stale must reject" end
        return true
    end)
    S:Register("recruit.disable_convergence", function()
        -- A later disable (T_disable > T_enable) is accepted over a stale enable,
        -- so a member who was offline at disable time converges when they pull.
        local tEnable, tDisable = 100, 200
        if not Recruitment:_AcceptConfig("GUILD", true, true, tDisable, tEnable) then
            return false, "disable must win over stale enable"
        end
        return true
    end)
    S:Register("recruit.send_gap", function()
        if not Recruitment:_CanSendNow(nil, 0, 30) then return false, "first send allowed" end
        if Recruitment:_CanSendNow(100, 129, 30) then return false, "29s < 30s must block" end
        if not Recruitment:_CanSendNow(100, 130, 30) then return false, "exactly 30s allowed" end
        if not Recruitment:_CanSendNow(100, 200, 30) then return false, "well past gap allowed" end
        return true
    end)
    S:Register("recruit.auto_cap", function()
        if not Recruitment:_AutoShouldContinue(0, 40) then return false, "0 of 40 continues" end
        if not Recruitment:_AutoShouldContinue(39, 40) then return false, "39 of 40 continues" end
        if Recruitment:_AutoShouldContinue(40, 40) then return false, "40 of 40 stops" end
        if Recruitment:_AutoShouldContinue(41, 40) then return false, "over cap stops" end
        return true
    end)
end

----------------------------------------------------------------------
-- Auto-invite: whisper hook + invite flow
----------------------------------------------------------------------
function Recruitment:RegisterAutoInviteEvent()
    local f = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_WHISPER")
    f:SetScript("OnEvent", function(_, _, msg, author)
        if GuildOS.Compat.IsSecret(msg, author) then return end  -- chat in lockdown: nothing readable
        local cfg = GuildOS.db.recruitment and GuildOS.db.recruitment.autoInvite
        if not cfg or not cfg.enabled then return end
        -- Anniversary and retail invite (one key press each where the game wants it, #449); WoW: Forever lets
        -- no addon invite (#256), and there the officer gets the /ginvite line to copy.
        if not (GuildOS.Compat.AddonMayInvite() or Recruitment:_InviteIsTyped()) then return end
        if not Recruitment:_MatchKeyword(msg, cfg.keyword) then return end
        local sender = author and (author:match("^([^-]+)") or author)
        if sender and sender ~= "" then
            Recruitment:_HandleKeywordWhisper(sender, author)
        end
    end)
end

-- Whether an invite here is a line the officer copies and sends (WoW: Forever, #256): the game lets no addon
-- invite, from a click either.
function Recruitment:_InviteIsTyped()
    local c = GuildOS.Client
    return not (c.isAnniversary or c.isRetail) and (CanGuildInvite and CanGuildInvite()) == true
end

-- An invite the whisper earned (#449). Through the officer action queue: at once where the game lets an addon
-- invite from an event, else on the next key press of the queue's binding or a click of its toast. On WoW:
-- Forever, the /ginvite line to copy. Without the queue (a test), at once.
-- `opts` (the family's job, Family:_OnInvite): `note`, what the line to copy says instead of "whispered the keyword";
-- `verb` and `label`, what the queue's toast says; `full`, the whole name to invite; `force`, always behind a key
-- press or a click, never at once (a job off the channel is somebody's word, not this officer's); `onDone`, after it
-- went. Only the caller's own `opts`: a keyword invite never picks up a family job left for the same name.
function Recruitment:_DoInvite(name, opts)
    local AQ = GuildOS.ActionQueue
    local full = opts and opts.full or nil
    if self:_InviteIsTyped() then
        if AQ then AQ:OfferTyped(full or name, opts and opts.note, opts and opts.onDone) end
        return
    end
    if not AQ then
        if opts and opts.force then return false end
        return self:_InviteNow(name, full)
    end
    AQ:Add({ kind = "guildInvite", key = "ginv:" .. name, name = (opts and opts.label) or name,
             verb = opts and opts.verb, force = opts and opts.force or nil,
             valid = function()
                 local BL = GuildOS.BanList
                 if BL and (BL:IsBanned(full or name) or BL:AllianceBansFor(full or name)) then return false end
                 return not self:_OnInviteCooldown(name, GetServerTime())
             end,
             run = function()
                 local went = self:_InviteNow(name, full)
                 if went and opts and opts.onDone then pcall(opts.onDone) end
                 return went
             end })
end

-- The family's job on a branch officer's client (Family:_OnInvite): the main is full and `full` (the whole name,
-- realm and all) whispered one of its officers. Only where this officer turned the auto-invite on, through its
-- level and class filters (a /who first), never on its own: the toast's key press or click accepts it, and on WoW:
-- Forever the officer copies the line. `asker` is who asked (shown: their word, not an order). `onDone` tells the
-- family it was taken. `forward`: an officer of the family sent them by hand (Family:Forward), whether or not the
-- main is full, and `main` is then the sender's guild; only what the officer reads changes. Whether it was offered.
function Recruitment:FamilyInvite(full, main, asker, onDone, forward)
    local cfg = GuildOS.db.recruitment and GuildOS.db.recruitment.autoInvite
    -- An officer's forward by hand is no auto-invite: it waits for this officer's click whether that switch is on or
    -- not (in game an officer with it off never saw a job sent to them). The automatic hand-off still needs it.
    if not (cfg and (cfg.enabled or forward)) then return false end
    local name = full:match("^([^-]+)") or full
    local BL = GuildOS.BanList
    if BL and (BL:IsBanned(full) or BL:AllianceBansFor(full)) then return false end
    if self:_OnInviteCooldown(name, GetServerTime()) then return false end
    local branch = GetGuildInfo("player") or "?"
    local typed = self:_InviteIsTyped()
    if forward then
        GuildOS:Print(string.format(L["%s, an officer of the family, sends you %s to invite to %s."], asker, full, branch))
    else
        GuildOS:Print(string.format(L["%s asks you to invite %s to %s (%s is full)."],
            asker, full, branch, main))
    end
    local opts = {
        full = full, force = true, onDone = onDone,
        label = string.format(L["%s, asked by %s"], name, asker),
        verb = string.format(L["invite to %s"], branch),
        note = forward
            and string.format(L["%s, an officer of the family, sends you %s to invite to %s. The game lets no addon invite here: copy the line and send it (Ctrl+C, Enter, Ctrl+V, Enter)."], asker, full, branch)
            or string.format(L["%s asks you to invite %s: %s is full and they come to %s. The game lets no addon invite here: copy the line and send it (Ctrl+C, Enter, Ctrl+V, Enter)."], asker, full, main, branch),
    }
    local filtered = cfg.enabled and ((cfg.minLevel or 0) > 0 or (cfg.classes and next(cfg.classes) ~= nil))
    local AQ = GuildOS.ActionQueue
    if filtered and not typed and AQ then
        -- The /who's own job: _FinishWho takes it for this /who only, and drops it whatever the answer.
        AQ:Add({ kind = "who", key = "who:" .. name, name = opts.label, force = true,
                 valid = function() return not self:_OnInviteCooldown(name, GetServerTime()) end,
                 retry = function() return self:_WhoWaits() end,
                 run = function()
                     if self._whoBusy then return false end
                     self._whoJob = { name = name, opts = opts }
                     local went = self:_QualifyAndInvite(name) ~= false
                     if not went then self._whoJob = nil end
                     return went
                 end })
        return true
    end
    self:_DoInvite(name, opts)
    return true
end

-- A job the family says another officer took (Family "took"): off this officer's queue.
function Recruitment:FamilyTaken(full)
    local name = full:match("^([^-]+)") or full
    if self._whoJob and self._whoJob.name == name then self._whoJob.opts = nil end
    local AQ = GuildOS.ActionQueue
    if not AQ then return end
    AQ:Remove("ginv:" .. name)
    AQ:Remove("who:" .. name)
    if AQ.DropTyped then AQ:DropTyped(full) end
end

function Recruitment:_InviteNow(name, full)
    local cfg = GuildOS.db.recruitment.autoInvite
    if not GuildOS.Compat.GuildInvite(full or name) then return false end
    if GuildOS.RecruitEngagement then GuildOS.RecruitEngagement:RecordInvite(name) end
    self:_MarkInvited(name, GetServerTime(), cfg.cooldownSec)
    GuildOS:Print(string.format(L["Auto-invited |cffFFFFFF%s|r to the guild."], name))
    return true
end

function Recruitment:_HandleKeywordWhisper(sender, author)
    local cfg = GuildOS.db.recruitment.autoInvite
    -- Ban gate (BanList already alerts on a banned whisper). The whole sender: on retail the realm
    -- tells a banned namesake from this realm's (issue #184).
    if GuildOS.BanList and GuildOS.BanList:IsBanned(author or sender) then return end
    -- The alliance's ban (audit M2): never invited by itself; the whisper's alert tells the officer why, and
    -- inviting is theirs to do by hand, where HoldInvite asks first.
    if GuildOS.BanList and GuildOS.BanList:AllianceBansFor(author or sender) then return end
    -- Cooldown
    if self:_OnInviteCooldown(sender, GetServerTime()) then return end
    -- The guild family's main is full (site spec 127): the newcomer is told so and goes to the branch, whose
    -- officers get the invite on the family's channel (Modules/Family.lua). Nothing is invited here.
    local F = GuildOS.Family
    if F and F:Redirect() then
        self:_MarkInvited(sender, GetServerTime(), cfg.cooldownSec)
        F:HandOff(sender, author)
        return
    end
    -- Full with no branch named for newcomers: never invited into a full main; the officer is told.
    if F and F.MainFull and F:MainFull() then
        self:_MarkInvited(sender, GetServerTime(), cfg.cooldownSec)
        GuildOS:Print(string.format(L["%s is full and guildos.me names no branch for newcomers: %s was not invited."],
            F:Mine() or "?", sender))
        return
    end
    -- Filters need a /who (#449). C_FriendList.SendWho wants a hardware event (wiki; /gos probe invite measures
    -- it): there the /who waits in the officer action queue, its key press runs it, and the invite follows (at
    -- once, or on the next key press). Where the officer copies the invite (Forever), the copy is the check.
    local filtered = (cfg.minLevel or 0) > 0 or (cfg.classes and next(cfg.classes) ~= nil)
    local AQ = GuildOS.ActionQueue
    if not filtered or self:_InviteIsTyped() then
        self:_DoInvite(sender)
    elseif GuildOS.Compat.NeedsHardware("who") and AQ then
        AQ:Add({ kind = "who", key = "who:" .. sender, name = sender,
                 valid = function() return not self:_OnInviteCooldown(sender, GetServerTime()) end,
                 retry = function() return self:_WhoWaits() end,
                 run = function() return self:_QualifyAndInvite(sender) ~= false end })
    else
        self:_QualifyLater(sender, 0)
    end
end

-- Whether a /who of the recruitment's would wait now: its own or the recruit scanner's is out (#467).
function Recruitment:_WhoWaits()
    local RS = GuildOS.RecruitScanner
    return (self._whoBusy or (RS and RS._scanBusy) or GuildOS.Compat.WhoWait() > 0) and true or false
end

-- Where a /who needs no key press: the check, or, while the scanner's /who is out, again a little later (a few
-- tries; the scanner's answer or timeout comes within its 6 s).
Recruitment.WHO_RETRY_SEC, Recruitment.WHO_RETRIES = 7, 3
function Recruitment:_QualifyLater(sender, tries)
    if self:_QualifyAndInvite(sender) ~= false then return end
    local RS = GuildOS.RecruitScanner
    local gapLeft = GuildOS.Compat.WhoWait()
    if not ((RS and RS._scanBusy) or gapLeft > 0) or tries >= self.WHO_RETRIES then return end
    GuildOS.Compat.After(math.max(gapLeft + 0.05, (RS and RS._scanBusy) and self.WHO_RETRY_SEC or 0), function()
        if not self:_OnInviteCooldown(sender, GetServerTime()) then self:_QualifyLater(sender, tries + 1) end
    end)
end

----------------------------------------------------------------------
-- What waits for a click on WoW: Forever (issue #61): the welcome for whoever joined. A queue, so a
-- burst of joins is one popup.
----------------------------------------------------------------------
local function addOnce(list, name, entry)
    for _, n in ipairs(list) do
        if (type(n) == "table" and n.name or n) == name then return false end
    end
    list[#list + 1] = entry or name
    return true
end

function Recruitment:QueueWelcome(name)
    self._pendingWelcomes = self._pendingWelcomes or {}
    addOnce(self._pendingWelcomes, name)
    -- The queue's key press sends it too (#449); the popup is its window, so the toast stays out.
    local AQ = GuildOS.ActionQueue
    if AQ then
        AQ:Add({ kind = "chat", key = "welcome", name = table.concat(self._pendingWelcomes, ", "),
                 verb = L["welcome"], ownWindow = true,
                 run = function()
                     local went = self:SendPendingWelcome()
                     if self.welcomePopup then self.welcomePopup:Hide() end
                     return went
                 end })
    end
    -- Never in combat, one popup at a time (audit B21): a join mid-fight waits for its end.
    GuildOS:ShowWhenClear("welcome", function() self:ShowWelcomePopup(); return self.welcomePopup end)
end

-- Why the game would refuse `msg` as a chat line, in the reader's words, or nil (#270). A "|" that is
-- not one of the game's own codes ("Welcome! | have fun") raises inside SendChatMessage, and the
-- welcome then never came, with nothing said.
function Recruitment.ChatTextProblem(msg)
    if type(msg) ~= "string" or strtrim(msg) == "" then return L["Nothing to send."] end
    if msg:find("|", 1, true) then return L["The game refuses the || character in a chat message. Use / or - instead."] end
    if msg:find("[\r\n]") then return L["A chat message has one line."] end
    if #msg > 255 then return L["The game sends at most 255 characters."] end
    return nil
end

-- The welcome as it goes out: the officers' text and, when they chose it and the guild has rules, the
-- invitation to /gos rules (#407), only when the whole still fits the game's 255 bytes (else the text
-- alone, as before). Pure on its arguments.
function Recruitment.WelcomeWithRules(base, withRules, hasRules)
    if type(base) ~= "string" or base == "" or not (withRules and hasRules) then return base end
    local full = base .. " " .. L["Type /gos rules to read the guild's rules."]
    if #full > 255 then return base end
    return full
end

-- Several welcomes, one drawn each time (#419). `welcomeMessages` is the whole list; its first is
-- also `welcomeMessage`, the one setting a client before #419 reads and writes, and that one wins
-- for the first place: a text set by such a client, or by /gos recruit welcome msg, is not lost.
Recruitment.WELCOME_MAX = 10

-- The officers' welcomes in order, the empty ones left out. Pure on `r`.
function Recruitment.WelcomeList(r)
    local out = {}
    if type(r) ~= "table" then return out end
    local function add(t)
        if type(t) == "string" and t ~= "" and #out < Recruitment.WELCOME_MAX then out[#out + 1] = t end
    end
    add(r.welcomeMessage)
    local list = r.welcomeMessages
    if type(list) == "table" then
        for i = 2, #list do add(list[i]) end
    end
    return out
end

local function writeWelcomes(r, list)
    local copy = {}
    for i, t in ipairs(list) do copy[i] = t end
    r.welcomeMessages = copy
    r.welcomeMessage = copy[1] or ""
end

----------------------------------------------------------------------
-- An officer's own welcomes (Discord, thanks Ley; approved by the maintainer). The guild's list stays the default
-- and syncs as before. "Use my own messages" copies it into a list of this character's that only they edit and that
-- never syncs (r.ownWelcomes[key], outside WelcomeSnapshot); when this character is the elected welcomer, the welcome
-- is drawn from it. "Back to the guild list" discards the copy. The guild's list is edited only by the GM or whoever
-- may configure recruitment.
----------------------------------------------------------------------
local function myKey() return GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName()) end

-- This character's own list, or nil while it uses the guild's.
function Recruitment:OwnWelcomes()
    local r = GuildOS.db and GuildOS.db.recruitment
    local own = r and type(r.ownWelcomes) == "table" and r.ownWelcomes[myKey()]
    if type(own) ~= "table" then return nil end
    local out = {}
    for _, t in ipairs(own) do
        if type(t) == "string" and t ~= "" and #out < Recruitment.WELCOME_MAX then out[#out + 1] = t end
    end
    return out
end

function Recruitment:UsesOwnWelcomes() return self:OwnWelcomes() ~= nil end

-- "Use my own messages": the guild's list, copied for this character.
function Recruitment:UseOwnWelcomes()
    local r = GuildOS.db and GuildOS.db.recruitment
    if not r or self:UsesOwnWelcomes() then return false end
    r.ownWelcomes = type(r.ownWelcomes) == "table" and r.ownWelcomes or {}
    r.ownWelcomes[myKey()] = Recruitment.WelcomeList(r)
    self._drawnWelcome = nil
    return true
end

-- "Back to the guild list": the copy discarded.
function Recruitment:BackToGuildWelcomes()
    local r = GuildOS.db and GuildOS.db.recruitment
    if not (r and type(r.ownWelcomes) == "table" and r.ownWelcomes[myKey()]) then return false end
    r.ownWelcomes[myKey()] = nil
    if next(r.ownWelcomes) == nil then r.ownWelcomes = nil end
    self._drawnWelcome = nil
    return true
end

-- Whether this character may change the guild's list: the GM, or whoever may configure recruitment.
-- One rule on both sides (the officer editing here, and every client taking the snapshot): the GM, or a rank up to
-- the one recruitment allows (minRankIndex). Pure on the rank.
function Recruitment.RankMayEditWelcomes(rankIndex)
    if type(rankIndex) ~= "number" then return false end
    local maxRank = (GuildOS.db and GuildOS.db.recruitment and tonumber(GuildOS.db.recruitment.minRankIndex)) or 2
    return rankIndex == 0 or rankIndex <= maxRank
end

function Recruitment:MayEditGuildWelcomes()
    if not (IsInGuild and IsInGuild()) then return false end
    local _, _, rankIndex = GetGuildInfo("player")
    return Recruitment.RankMayEditWelcomes(rankIndex)
end

-- Whether `sender` (a guild member's name off the wire) may change the guild's list: the GM, or a rank up to the
-- one recruitment allows (minRankIndex, as CanUseRecruitment), by the roster. Unknown on the roster: no.
function Recruitment:SenderMayEditWelcomes(sender)
    if type(sender) ~= "string" or sender == "" then return false end
    if GuildOS:HasRankUpToByName(sender, 0) then return true end
    local maxRank = (GuildOS.db and GuildOS.db.recruitment and tonumber(GuildOS.db.recruitment.minRankIndex)) or 2
    return maxRank >= 0 and GuildOS:HasRankUpToByName(sender, maxRank) and true or false
end

-- The list the welcome card edits and this client draws from: its own when it has one, else the guild's.
function Recruitment:EditableWelcomes()
    return self:OwnWelcomes() or Recruitment.WelcomeList(GuildOS.db.recruitment)
end
Recruitment.ActiveWelcomes = Recruitment.EditableWelcomes

local function writeOwn(list)
    local r = GuildOS.db.recruitment
    r.ownWelcomes = type(r.ownWelcomes) == "table" and r.ownWelcomes or {}
    local copy = {}
    for k, t in ipairs(list) do copy[k] = t end
    r.ownWelcomes[myKey()] = copy
    Recruitment._drawnWelcome = nil
end

-- Puts `text` at place `i` of the list, or adds it at the end when `i` is past it. False and why
-- when the game would refuse it, when the list is full, or when it is the guild's and this character may not change it.
function Recruitment:SetWelcome(i, text)
    local r = GuildOS.db.recruitment
    if not r then return false end
    local problem = Recruitment.ChatTextProblem(text)
    if problem then return false, problem end
    local own = self:OwnWelcomes()
    if not own and not self:MayEditGuildWelcomes() then return false, L["Only the Guild Master, or who may configure recruitment, changes the guild's welcome messages. Tick \"Use my own messages\" to write yours."] end
    local list = own or Recruitment.WelcomeList(r)
    if i > #list then
        if #list >= Recruitment.WELCOME_MAX then return false end
        list[#list + 1] = text
    else
        list[i] = text
    end
    if own then writeOwn(list) return true end
    writeWelcomes(r, list)
    self:WelcomeChanged(true)   -- the messages themselves
    return true
end

-- Takes place `i` off the list; the last welcome left stays.
function Recruitment:RemoveWelcome(i)
    local r = GuildOS.db.recruitment
    local own = self:OwnWelcomes()
    if not own and not self:MayEditGuildWelcomes() then return false, L["Only the Guild Master, or who may configure recruitment, changes the guild's welcome messages. Tick \"Use my own messages\" to write yours."] end
    local list = own or Recruitment.WelcomeList(r)
    if #list <= 1 or not list[i] then return false end
    table.remove(list, i)
    if own then writeOwn(list) return true end
    writeWelcomes(r, list)
    self:WelcomeChanged(true)   -- the messages themselves
    return true
end

-- One of `list`, never `last` while another one is there. `rnd(n)` gives 1..n (math.random). Pure.
function Recruitment.PickWelcome(list, last, rnd)
    if type(list) ~= "table" or #list == 0 then return nil end
    local pool = {}
    for _, t in ipairs(list) do
        if t ~= last then pool[#pool + 1] = t end
    end
    if #pool == 0 then pool = list end
    return pool[(rnd or math.random)(#pool)]
end

-- The welcomes for a member who returns (#449, specs/salao/saidas.md): a second list, empty by default, the empty
-- ones left out. Pure on `r`.
function Recruitment.WelcomeBackList(r)
    local out = {}
    local list = type(r) == "table" and r.welcomeBackMessages
    if type(list) ~= "table" then return out end
    for _, t in ipairs(list) do
        if type(t) == "string" and t ~= "" and #out < Recruitment.WELCOME_MAX then out[#out + 1] = t end
    end
    return out
end

-- Puts `text` at place `i` of the returning members' list, or adds it past the end. False and why when the game
-- would refuse it, or when the list is full.
function Recruitment:SetWelcomeBack(i, text)
    local r = GuildOS.db.recruitment
    if not r then return false end
    local problem = Recruitment.ChatTextProblem(text)
    if problem then return false, problem end
    if not self:MayEditGuildWelcomes() then return false, L["Only the Guild Master, or who may configure recruitment, changes the guild's welcome messages. Tick \"Use my own messages\" to write yours."] end
    local list = Recruitment.WelcomeBackList(r)
    if i > #list then
        if #list >= Recruitment.WELCOME_MAX then return false end
        list[#list + 1] = text
    else
        list[i] = text
    end
    r.welcomeBackMessages = list
    self:WelcomeChanged(true)   -- the messages themselves
    return true
end

-- Takes place `i` off the returning members' list; the last one may go (the normal welcome is used then).
function Recruitment:RemoveWelcomeBack(i)
    local r = GuildOS.db.recruitment
    if not self:MayEditGuildWelcomes() then return false, L["Only the Guild Master, or who may configure recruitment, changes the guild's welcome messages. Tick \"Use my own messages\" to write yours."] end
    local list = Recruitment.WelcomeBackList(r)
    if not list[i] then return false end
    table.remove(list, i)
    r.welcomeBackMessages = list
    self:WelcomeChanged(true)   -- the messages themselves
    return true
end

-- What the welcome back fills in, when `who` is one member the history knows as a former one (an officer's
-- client: the history is theirs): { days = days away, since = the date they left }. Nil otherwise: several who
-- joined at once get the welcome for everybody.
function Recruitment:BackInfo(who)
    local names = type(who) == "table" and who or { who }
    local MH = GuildOS.MemberHistory
    if #names ~= 1 or type(names[1]) ~= "string" or not (MH and MH.ReturnInfo) or not GuildOS:IsOfficer() then return nil end
    local key = MH:KeyOf(names[1])
    local info = key and MH:ReturnInfo(key)
    if not info then return nil end
    return { days = info.away, since = GuildOS:DateText(info.leftAt, "/%Y") }
end

-- The welcome this client would send now (and shows in the Forever popup before the click). The
-- one drawn stays until it is sent, so the popup shows the line the click posts; a draw no longer
-- on the list is drawn again. `back` (BackInfo's): one of the returning members' list, when it has any.
function Recruitment:WelcomeMessage(back)
    local r = GuildOS.db.recruitment
    local GR = GuildOS.GuildRules
    local backList = back and Recruitment.WelcomeBackList(r) or {}
    if #backList > 0 then
        local drawnBack = self._drawnBack
        local held = false
        for _, t in ipairs(backList) do
            if t == drawnBack then held = true break end
        end
        if not held then
            drawnBack = Recruitment.PickWelcome(backList, r and r.welcomeBackLast)
            self._drawnBack = drawnBack
        end
        self._usedBack = true
        return Recruitment.WelcomeWithRules(drawnBack, r ~= nil and r.welcomeRules == true, GR ~= nil and GR:HasRules())
    end
    self._usedBack = nil
    -- The elected welcomer's own list when they have one, else the guild's.
    local list = self:ActiveWelcomes()
    local drawn = self._drawnWelcome
    local still = false
    for _, t in ipairs(list) do
        if t == drawn then still = true break end
    end
    if not still then
        drawn = Recruitment.PickWelcome(list, r and r.welcomeLast)
        self._drawnWelcome = drawn
    end
    return Recruitment.WelcomeWithRules(drawn, r ~= nil and r.welcomeRules == true,
        GR ~= nil and GR:HasRules())
end

-- A welcome went out: the next one is drawn among the others.
function Recruitment:_WelcomeSent()
    local r = GuildOS.db.recruitment
    if self._usedBack then
        if r and self._drawnBack then r.welcomeBackLast = self._drawnBack end
        self._drawnBack, self._usedBack = nil, nil
        return
    end
    if r and self._drawnWelcome then r.welcomeLast = self._drawnWelcome end
    self._drawnWelcome = nil
end

-- The one way a welcome reaches guild chat, clicked (Forever) or on its own (Anniversary): the text
-- is checked first and a send the game raises on is said, never lost (#270). True when it went.
-- The welcome's placeholders: {name} (also {nome}, {player}) becomes who joined — several joined at once, their
-- names joined by commas — and {guild} the guild's name. Names go without their realm. Case does not matter.
-- `back` (a member who returns, BackInfo's): {days} (also {dias}) the days they were away, {since} (also {desde}) the
-- date they left; without it those stay as written.
function Recruitment.FillWelcome(msg, who, back)
    if type(msg) ~= "string" then return msg end
    local names = type(who) == "table" and who or (who and { who } or {})
    local short = {}
    for _, n in ipairs(names) do
        local nm = tostring(n)
        short[#short + 1] = (GuildOS.ShortName and GuildOS:ShortName(nm)) or nm:match("^([^-]+)") or nm
    end
    local joined = table.concat(short, ", ")
    local guild = (GetGuildInfo and GetGuildInfo("player")) or ""
    local out = msg:gsub("{(%a+)}", function(key)
        local k = key:lower()
        if k == "name" or k == "nome" or k == "player" then return joined end
        if k == "guild" or k == "guilda" then return guild end
        if back and (k == "days" or k == "dias") then return tostring(back.days or "?") end
        if back and (k == "since" or k == "desde") then return tostring(back.since or "?") end
        return nil
    end)
    -- A name placeholder with nobody to name (a test from /gos) leaves no stray comma.
    out = out:gsub("%s+([,!.?])", "%1"):gsub("^%s+", "")
    return out
end

function Recruitment:SendWelcomeText(msg, who, back)
    msg = Recruitment.FillWelcome(msg, who, back)
    local problem = Recruitment.ChatTextProblem(msg)
    if problem then
        GuildOS:Print(string.format(L["The welcome was not sent: %s"], problem))
        return false
    end
    local ok, err = pcall(SendChatMessage, msg, "GUILD")
    if not ok then
        GuildOS:Print(string.format(L["The welcome was not sent: %s"], tostring(err)))
        return false
    end
    self:_WelcomeSent()
    self:_AnnounceSent(who)
    if who then
        local w = type(who) == "table" and table.concat(who, ", ") or tostring(who)
        GuildOS:Print(L["Welcome message sent for |cffFFFFFF"] .. w .. L["|r in guild chat."])
    end
    return true
end

-- The click: one welcome in guild chat for everyone waiting. False when nobody is, or when the
-- game would not take the text: whoever waits keeps waiting for the fixed one.
function Recruitment:SendPendingWelcome()
    local list = self._pendingWelcomes
    local back = list and self:BackInfo(list)
    local msg = self:WelcomeMessage(back)
    if not list or #list == 0 or not msg or msg == "" then return false end
    if not self:SendWelcomeText(msg, list, back) then return false end
    self._pendingWelcomes = {}
    if GuildOS.ActionQueue then GuildOS.ActionQueue:Remove("welcome") end
    return true
end

-- Another officer claimed a welcome this one also has waiting for a click (issue #128). The
-- tie-break gives the officers 2 seconds to hear each other's intents, and an addon message can
-- take longer behind the guild's sync traffic, so two of them can each believe they won. The
-- claims they then exchange settle it the same way on both sides: the lower name keeps it.
function Recruitment:OnWelcomeClaim(member, sender)
    -- Welcomed, guild-wide: this client never sends it within WELCOME_ONCE (#449).
    if GuildOS.db and GuildOS.db.recruitment then self:MarkWelcomed(member) end
    -- Counted: a fallback popup (WELCOME_FALLBACK) stands down for a claim newer than the one it is covering for.
    self._claimsHeard = self._claimsHeard or {}
    local k = Recruitment.StableName(member)
    self._claimsHeard[k] = (self._claimsHeard[k] or 0) + 1
    self._claimBy = self._claimBy or {}
    local by = GuildOS:SenderName(sender) or sender
    if k ~= "" and Recruitment.StableName(by) ~= Recruitment.StableName(GuildOS.Compat.PlayerName()) then
        self._claimBy[k] = by
        -- WoW: Forever: every officer has the popup; a claim only says who has theirs open. Said once, nothing closes.
        if GuildOS.Compat.NeedsClick() then
            self:_SayStoodDown(member, by)
            return
        end
    end
    local list = self._pendingWelcomes
    if not list then return end
    -- The same order as the election (StableName): the realm plays no part; Forever's surnames are the roster's.
    if not Recruitment.SortsBefore(GuildOS:SenderName(sender) or sender, GuildOS.Compat.PlayerName()) then return end
    self:_DropPending(member)
end

-- Takes `member` off the popup (StableName: the game's line and a claim may spell the case apart). The officer action
-- queue's entry goes with the last one, so no key press sends it from here either; the popup is redrawn without them,
-- or hidden when nobody is left. Whether one was taken off.
function Recruitment:_DropPending(member)
    local list = self._pendingWelcomes
    if not list then return false end
    local key, dropped = Recruitment.StableName(member), false
    for i = #list, 1, -1 do
        if Recruitment.StableName(list[i]) == key then table.remove(list, i); dropped = true end
    end
    if not dropped then return false end
    -- (Still others waiting: the entry stays; its key press sends the list as it is now.)
    if #list == 0 then
        if GuildOS.ActionQueue then GuildOS.ActionQueue:Remove("welcome") end
        -- Not shown yet (combat, another popup first): it never comes.
        if GuildOS.CancelWhenClear then GuildOS:CancelWhenClear("welcome") end
    end
    -- With none left the window closes; the one on screen is redrawn; one not shown yet goes through the queue,
    -- never straight onto the screen inside an instance or a fight (#612).
    local f = self.welcomePopup
    if #list == 0 or (f and f.IsShown and f:IsShown()) then
        self:ShowWelcomePopup()
    else
        GuildOS:ShowWhenClear("welcome", function() self:ShowWelcomePopup(); return self.welcomePopup end)
    end
    return true
end

----------------------------------------------------------------------
-- The welcome is the guild's, not each officer's (#449): the switch, the welcomes (and the ones for members who
-- return), the Discord and the rules' ending travel as one snapshot on the officers' guild settings ("guildcfg",
-- act "welcome", over GUILD: WoW: Forever has no OFFICER channel, and the text is posted in guild chat anyway),
-- officer-signed (SyncService checks the sender), the newest stamp winning on every client; an equal stamp goes
-- to the lower author name, so two officers' first runs settle the same everywhere. A client before it reads the
-- act as an officer threshold with no `max`, which it ignores.
--   r.welcomeCfgAt, r.welcomeCfgBy   -- the stamp and the officer who last changed it
-- First run: an officer whose client holds a welcome the guild never stamped shares it with the lowest stamp
-- (MIGRATE_REV), so any officer's real change wins over it.
----------------------------------------------------------------------
Recruitment.MIGRATE_REV = 1
local function serverNow() return (GetServerTime and GetServerTime()) or (time and time()) or os.time() end

----------------------------------------------------------------------
-- Why a welcome did not come from this client (Forever report: "only works sometimes", with nothing said). Every early
-- way out of a join records its reason here, the last SKIP_KEEP of them, newest first, and in the debug log; they are
-- read with /gos welcome why and in the welcome card's status line. Nothing is sent anywhere.
--   reason: "secret" (chat in lockdown), "notReady" (the first seconds after login), "off" (the guild's switch),
--   "rank" (detail "2 > 1"), "popupsOff" (this character's join popups), "recent" (welcomed within WELCOME_ONCE;
--   detail: who claimed it), "claimed" (detail: the officer who has it), "welcomed" (already in /g; detail: by whom),
--   "noMessage" (no welcome written).
----------------------------------------------------------------------
Recruitment.SKIP_KEEP = 10
function Recruitment:_Skip(name, reason, detail)
    self._skips = self._skips or {}
    table.insert(self._skips, 1, { name = name or "?", reason = reason, detail = detail, at = serverNow() })
    while #self._skips > Recruitment.SKIP_KEEP do table.remove(self._skips) end
    if GuildOS.Logger and GuildOS.Logger.Debug then
        pcall(GuildOS.Logger.Debug, "welcome skipped: " .. tostring(name) .. " (" .. tostring(reason)
            .. (detail and (": " .. tostring(detail)) or "") .. ")")
    end
end

-- One skip in words: "Ana — assumidas por Bruno". Pure but for L.
function Recruitment.SkipText(e)
    if type(e) ~= "table" then return "" end
    local why
    if e.reason == "secret" then why = L["chat was locked (combat or an instance)"]
    elseif e.reason == "notReady" then why = L["right after login, before the roster loaded"]
    elseif e.reason == "off" then why = L["the guild's welcome is off"]
    elseif e.reason == "rank" then why = string.format(L["not an officer rank (%s)"], tostring(e.detail or "?"))
    elseif e.reason == "popupsOff" then why = L["your join popups are off"]
    elseif e.reason == "recent" then why = L["already welcomed in the last 10 minutes"]
    elseif e.reason == "claimed" then why = string.format(L["claimed by %s"], tostring(e.detail or "?"))
    elseif e.reason == "welcomed" then why = string.format(L["already welcomed by %s"], tostring(e.detail or "?"))
    elseif e.reason == "noMessage" then why = L["no welcome message written"]
    else why = tostring(e.reason) end
    return string.format(L["%s — %s"], tostring(e.name or "?"), why)
end

-- The status line: the newest skip, or nil when none.
function Recruitment:LastSkipLine()
    local e = self._skips and self._skips[1]
    if not e then return nil end
    return string.format(L["Welcome skipped: %s"], Recruitment.SkipText(e))
end
Recruitment.WELCOME_STAMP_SLACK = 300
local DISCORD_MAX = 100

-- The snapshot this client holds, as it travels. Pure on `r`.
function Recruitment.WelcomeSnapshot(r)
    if type(r) ~= "table" then return nil end
    return { on = r.welcomeEnabled and true or false, msgs = Recruitment.WelcomeList(r),
             back = Recruitment.WelcomeBackList(r), discord = type(r.discord) == "string" and r.discord or "",
             rules = r.welcomeRules == true, by = r.welcomeCfgBy,
             msgsAt = tonumber(r.welcomeMsgsAt) or tonumber(r.welcomeCfgAt) }
end

-- A snapshot off the network, checked field by field, or nil.
function Recruitment.ValidWelcome(d)
    if type(d) ~= "table" then return nil end
    local function list(t)
        local out = {}
        if type(t) ~= "table" then return out end
        for i = 1, math.min(#t, Recruitment.WELCOME_MAX) do
            local x = t[i]
            if type(x) == "string" and x ~= "" and not Recruitment.ChatTextProblem(x) then out[#out + 1] = x end
        end
        return out
    end
    local discord = type(d.discord) == "string" and GuildOS:SanitizeUserText(d.discord, DISCORD_MAX) or ""
    local by = type(d.by) == "string" and d.by ~= "" and GuildOS:SanitizeUserText(d.by, 48) or nil
    return { on = d.on == true, msgs = list(d.msgs), back = list(d.back), discord = discord, rules = d.rules == true, by = by,
             msgsAt = GuildOS.Finite(d.msgsAt) }
end

-- The officer changed the welcome here: a new stamp, and the snapshot to the officers a moment later (a card's Save
-- changes several things at once: one envelope).
-- `messages`: the guild's welcomes themselves changed (the lists), stamped apart: only who may edit them sends them,
-- while the switch, the Discord and the rules' ending travel from any officer as before.
function Recruitment:WelcomeChanged(messages)
    local r = GuildOS.db and GuildOS.db.recruitment
    if not (r and GuildOS:IsOfficer()) then return end
    local now = serverNow()
    r.welcomeCfgAt = math.max(now, (tonumber(r.welcomeCfgAt) or 0) + 1)
    if messages then r.welcomeMsgsAt = r.welcomeCfgAt end
    r.welcomeCfgBy = GuildOS:ShortName(GuildOS.Compat.PlayerName())
    if self._welcomePublishSoon then return end
    self._welcomePublishSoon = true
    GuildOS.Compat.After(1, function()
        Recruitment._welcomePublishSoon = nil
        GuildOS:SafeCall(Recruitment.PublishWelcome, Recruitment)
    end)
end

-- To the guild: on a change, on the officers' regular sync and their answer to a request. A client whose welcome
-- the guild never stamped shares it at MIGRATE_REV (the first run).
function Recruitment:PublishWelcome()
    local r = GuildOS.db and GuildOS.db.recruitment
    if not (r and GuildOS.SyncService and GuildOS:IsOfficer()) then return end
    if not r.welcomeCfgAt then
        if #Recruitment.WelcomeList(r) == 0 then return end
        r.welcomeCfgAt, r.welcomeCfgBy = Recruitment.MIGRATE_REV, GuildOS:ShortName(GuildOS.Compat.PlayerName())
    end
    GuildOS.SyncService:Publish("guildcfg", "welcome", Recruitment.WelcomeSnapshot(r), { rev = r.welcomeCfgAt })
end

-- From an officer over GUILD (SyncService checked it): the newest stamp wins; an equal one, the lower author.
function Recruitment:OnWelcomeConfigSync(env, sender)
    local r = GuildOS.db and GuildOS.db.recruitment
    if not r or type(env) ~= "table" or env.act ~= "welcome" then return false end
    local at = GuildOS.Finite(env.rev)
    if not (at and at > 0) then return false end
    at = math.min(at, serverNow() + Recruitment.WELCOME_STAMP_SLACK)
    local d = Recruitment.ValidWelcome(env.data)
    if not d then return false end
    local by = d.by or (sender and GuildOS:ShortName(sender)) or "?"
    local held = tonumber(r.welcomeCfgAt)
    local newer = not (held and (at < held or (at == held and (by or ""):lower() >= (r.welcomeCfgBy or ""):lower())))
    -- The messages: only from the GM or whoever may configure recruitment (the same rule as editing them here, by
    -- the sender's rank on the roster), and by their own stamp, so another officer's later switch never hides them.
    local mAt = math.min(d.msgsAt or at, at)
    local heldM = tonumber(r.welcomeMsgsAt) or held or 0
    local msgsNewer = Recruitment:SenderMayEditWelcomes(sender) and (mAt > heldM or (newer and mAt == heldM))
    if not newer and not msgsNewer then return false end
    if msgsNewer then
        if #d.msgs > 0 then writeWelcomes(r, d.msgs) end
        r.welcomeBackMessages = d.back
        r.welcomeMsgsAt = mAt
    end
    if newer then
        r.welcomeEnabled, r.discord, r.welcomeRules = d.on, d.discord, d.rules
        r.welcomeCfgAt, r.welcomeCfgBy = at, by
    end
    self._drawnWelcome, self._drawnBack = nil, nil
    if self.welcomeUiRefresh then GuildOS:SafeCall(self.welcomeUiRefresh) end
    return true
end

-- "Shared with the officers · last changed by Ana, 03/11 21:40", or nil before anybody stamped it.
function Recruitment:WelcomeSharedText()
    local r = GuildOS.db and GuildOS.db.recruitment
    if not (r and r.welcomeCfgAt) then return L["Shared with the officers: saving here sets it for all of them."] end
    if r.welcomeCfgAt <= Recruitment.MIGRATE_REV then
        return string.format(L["Shared with the officers · from %s's client"], r.welcomeCfgBy or "?")
    end
    return string.format(L["Shared with the officers · last changed by %s, %s"], r.welcomeCfgBy or "?",
        GuildOS:DateText(r.welcomeCfgAt, " %H:%M"))
end

----------------------------------------------------------------------
-- Who sends the welcome (#449: "more than one officer always sends it"). No race: every officer's client reads the
-- same guild roster and ranks the officers online by their name (without the realm, lower case, as the roster
-- spells it on every client: WoW: Forever's "First Surname" alike), its own character always counted. The first
-- sends WELCOME_FIRST seconds after the game's line, each next one WELCOME_STEP seconds later only if no officer's
-- claim came by then (the first is offline in a way the roster has not shown, runs no Guild OS, or an old one). The
-- claim and the intent go on the ALERT priority, ahead of the guild's sync traffic; the intent still goes out for
-- the officers on a client before this, whose own tie-break reads it. A claim, sent or heard, marks the member
-- welcomed for WELCOME_ONCE seconds on this client (kept over a /reload): never welcomed twice in that time.
-- Only the game's line starts a welcome; the roster diff (MemberHistory) never does.
----------------------------------------------------------------------
Recruitment.WELCOME_FIRST = 1
Recruitment.WELCOME_STEP = 5
Recruitment.WELCOME_ONCE = 600
-- Where the welcome waits for a click (WoW: Forever): the popup's wait, CLICK_MIN to CLICK_MAX seconds, CLICK_STEP more
-- for each officer before this one in the election, and up to CLICK_JITTER at random, so two officers' popups seldom
-- come at the same moment. Pure but for `rnd` (math.random by default).
Recruitment.CLICK_MIN, Recruitment.CLICK_MAX, Recruitment.CLICK_STEP, Recruitment.CLICK_JITTER = 2, 8, 1.5, 1.5
function Recruitment.ClickDelay(place, rnd)
    local r = (rnd or math.random)()
    local d = Recruitment.CLICK_MIN + math.max(0, tonumber(place) or 0) * Recruitment.CLICK_STEP + r * Recruitment.CLICK_JITTER
    return math.min(d, Recruitment.CLICK_MAX)
end

-- An officer away from the keyboard (v2.15.0 report: "the welcome popup does not work"): the first officer in the
-- election claims the welcome when its popup opens, and every other officer stands down. When that officer was AFK
-- the popup sat on an empty screen and nobody else ever saw one. Now an away officer is left out of everyone's count
-- (the roster's status), its own client waits AWAY_DELAY before it would claim, and when a claim is heard but no
-- welcome follows in /g (no WELCOME_SENT, no line naming the member) within WELCOME_FALLBACK seconds, the other
-- officers get the popup, one after another by their place.
Recruitment.AWAY_DELAY = 20
Recruitment.WELCOME_FALLBACK = 45

-- Whether a roster status says away: 1 (AFK) or 2 (DND) on the modern roster, "<AFK>"/"<DND>" on an older one. Pure.
function Recruitment.RosterAway(status)
    if type(status) == "number" then return status == 1 or status == 2 end
    if type(status) == "string" then return status ~= "" and status ~= "0" end
    return false
end

-- Whether this character is AFK or DND now.
function Recruitment.SelfAway()
    return GuildOS.Compat.PlayerAway and GuildOS.Compat.PlayerAway() or false
end

-- How a name is compared: the roster's name without the realm, lower case; the realm after it, apart.
function Recruitment.StableName(name)
    if type(name) ~= "string" or name == "" then return "" end
    local shortName = (GuildOS:ShortName(name) or name):lower()
    return shortName
end

-- Whether officer name `a` goes before `b` (StableName's order). Pure.
function Recruitment.SortsBefore(a, b)
    return Recruitment.StableName(a) < Recruitment.StableName(b)
end

-- This client's place (0 = first) among the officers online in the roster, by StableName.
function Recruitment:WelcomePlace()
    local me = Recruitment.StableName(GuildOS.Compat.PlayerName())
    local maxRank = (GuildOS.db and GuildOS.db.settings and GuildOS.db.settings.officerMaxRank) or 1
    local before, seen = 0, {}
    for i = 1, GetNumGuildMembers() or 0 do
        local full, _, rankIndex, _, _, _, _, _, online, status = GetGuildRosterInfo(i)
        local n = full and Recruitment.StableName(full)
        -- An officer the roster shows away (AFK, DND) is not before anybody: their client stays out (SelfAway).
        if n and n ~= "" and online and rankIndex and rankIndex <= maxRank and n ~= me and not seen[n]
            and not Recruitment.RosterAway(status) then
            seen[n] = true
            if n < me then before = before + 1 end
        end
    end
    return before
end

local function welcomedStore()
    local r = GuildOS.db and GuildOS.db.recruitment
    if not r then return {} end
    r.welcomedAt = type(r.welcomedAt) == "table" and r.welcomedAt or {}
    return r.welcomedAt
end

-- Whether `name` was welcomed (here or by a claim heard) within WELCOME_ONCE seconds.
function Recruitment:RecentlyWelcomed(name, now)
    now = now or serverNow()
    local t = welcomedStore()[Recruitment.StableName(name)]
    return t ~= nil and now - t < Recruitment.WELCOME_ONCE
end

-- `name` is welcomed (a claim sent or heard): kept WELCOME_ONCE seconds; the old marks go.
function Recruitment:MarkWelcomed(name, now)
    now = now or serverNow()
    local s = welcomedStore()
    for k, t in pairs(s) do
        if type(t) ~= "number" or now - t >= Recruitment.WELCOME_ONCE then s[k] = nil end
    end
    local k = Recruitment.StableName(name)
    if k ~= "" then s[k] = now end
end

function Recruitment:DismissPendingWelcome()
    self._pendingWelcomes = {}
    if GuildOS.ActionQueue then GuildOS.ActionQueue:Remove("welcome") end
end

----------------------------------------------------------------------
-- Welcomed by somebody else, whatever their client (v2.11.1, WoW: Forever: an officer's popup stayed up after another
-- officer's welcome was in /g). The claim above is sent before the click and only counts from an officer, by this
-- client's officer ranks, who sorts first; a client whose claim was lost, ignored or never sent (an older version, a
-- welcome typed by hand) left the others' popups up. Two more signals now close it, for anybody:
--   * WELCOME_SENT over GUILD when a welcome actually went out (the click, or the automatic one), from any guildmate;
--   * any guild member's /g line within WELCOME_WATCH seconds of the join that names who joined: the whole name or
--     the first one, case and accents aside. What closes is only this client's popup: nothing is ever sent for it.
----------------------------------------------------------------------
Recruitment.WELCOME_WATCH = 300

-- Lower case, without accents (ModAlerts' fold when it is loaded). Pure.
function Recruitment.NameFold(s)
    s = tostring(s or "")
    local MA = GuildOS.ModAlerts
    if MA and MA.Fold then return MA.Fold(s) end
    return s:lower()
end

local function escapePattern(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end

-- What counts as a welcome in /g (Forever report, Scoob: "the auto welcome only works sometimes"): a line naming the
-- member by the first name alone ("oi Ana", another addon's greeting) closed every officer's popup. Now a line counts
-- when it names the whole name ("First Surname"), or the first name beside one of these welcome words, in any of the
-- game's languages (guild chat mixes them). A one-word name is its whole name. Folded like the line (NameFold).
Recruitment.WELCOME_WORDS = {
    enUS = { "welcome", "wb", "welcome back" },
    ptBR = { "bem-vindo", "bem-vinda", "bem-vindos", "bem-vindas", "bem vindo", "bem vinda", "bem vindos", "boas-vindas", "boas vindas" },
    esES = { "bienvenido", "bienvenida", "bienvenidos", "bienvenidas" },
    deDE = { "willkommen" },
    frFR = { "bienvenue" },
    itIT = { "benvenuto", "benvenuta", "benvenuti" },
    ruRU = { "добро пожаловать" },
    koKR = { "환영" },
    zhCN = { "欢迎" },
    zhTW = { "歡迎" },
}

local function hasWord(line, word)
    if word:find("^[\128-\255]") and not word:find("[%w]") then
        return line:find(word, 1, true) ~= nil   -- CJK and the like: no word edges to find
    end
    return line:find("%f[%w\128-\255]" .. escapePattern(word) .. "%f[^%w\128-\255]") ~= nil
end

-- Whether the folded line carries a welcome word. Pure.
function Recruitment.HasWelcomeWord(line)
    for _, words in pairs(Recruitment.WELCOME_WORDS) do
        for _, w in ipairs(words) do
            if hasWord(line, Recruitment.NameFold(w)) then return true end
        end
    end
    return false
end

-- Whether the chat line `text` welcomes `name` ("First Surname" or "First"): the whole name as words of their own, or
-- the first name with a welcome word, case and accents aside. Pure.
function Recruitment.MentionsName(text, name)
    if type(text) ~= "string" or type(name) ~= "string" then return false end
    local line = Recruitment.NameFold(text)
    local whole = Recruitment.NameFold(GuildOS:ShortName(name) or name):gsub("%-", " ")
    whole = strtrim(whole)
    if whole == "" then return false end
    if hasWord(line, whole) then return true end
    local first = whole:match("^(%S+)")
    if not first or first == whole or #first < 2 then return false end
    return hasWord(line, first) and Recruitment.HasWelcomeWord(line)
end

-- The game said `name` joined: its /g mentions are watched for WELCOME_WATCH seconds.
function Recruitment:WatchJoin(name, now)
    local key = Recruitment.StableName(name)
    if key == "" then return end
    self._joinWatch = self._joinWatch or {}
    self._joinWatch[key] = { name = name, at = now or serverNow() }
end

-- A line of /g (CHAT_MSG_GUILD) from `author`: a member who joined lately and whom it names is welcomed. Returns
-- whether one was.
function Recruitment:OnGuildLine(msg, author, now)
    local watch = self._joinWatch
    if not watch or next(watch) == nil or type(msg) ~= "string" then return false end
    now = now or serverNow()
    local by = type(author) == "string" and (GuildOS:SenderName(author) or author) or nil
    local byKey = by and Recruitment.StableName(by) or ""
    local any = false
    for key, w in pairs(watch) do
        if now - w.at > Recruitment.WELCOME_WATCH then
            watch[key] = nil
        elseif key ~= byKey and Recruitment.MentionsName(msg, w.name) then
            self:WelcomeHandled(w.name, by)
            any = true
        end
    end
    return any
end

-- `name` was welcomed by `by` (a WELCOME_SENT heard, or their /g line): never sent from here, the popup closes.
function Recruitment:WelcomeHandled(name, by)
    if type(name) ~= "string" or name == "" then return end
    if GuildOS.db and GuildOS.db.recruitment then self:MarkWelcomed(name) end
    self._welcomedRecently = self._welcomedRecently or {}
    self._welcomedRecently[name] = true
    self._welcomedRecently[name .. "_sent"] = true
    self._welcomeDone = self._welcomeDone or {}
    self._welcomeDone[Recruitment.StableName(name)] = true   -- the welcome is in /g: no fallback popup
    if by then
        self._welcomedBy = self._welcomedBy or {}
        self._welcomedBy[Recruitment.StableName(name)] = by
    end
    if self._joinWatch then self._joinWatch[Recruitment.StableName(name)] = nil end
    if self:_DropPending(name) and by and GuildOS.Print then
        GuildOS:Print(string.format(L["%s was already welcomed by %s."], name, by))
    end
end

-- From a guildmate over GUILD: the welcome for these members (";" apart) went out.
function Recruitment:OnWelcomeSent(data, sender)
    if type(data) ~= "string" then return end
    local by = GuildOS:SenderName(sender) or sender
    for name in data:gmatch("[^;]+") do
        if #name <= 48 then self:WelcomeHandled(name, by) end
    end
end

-- The welcome for `who` (a name or a list) went out from here: the other clients close their popups.
function Recruitment:_AnnounceSent(who)
    local CS = GuildOS.CommSystem
    if not (CS and CS.MSG_TYPES.WELCOME_SENT) then return end
    local names = type(who) == "table" and table.concat(who, ";") or tostring(who or "")
    -- Never in the way of the welcome itself, which is already in /g.
    if names ~= "" then pcall(CS.SendMessage, CS, CS.MSG_TYPES.WELCOME_SENT, names, nil, "ALERT") end
end

-- Async /who lookup, one query at a time. Fail-safe: on timeout / no result,
-- apply whoFallback ("skip" = do NOT invite).
function Recruitment:_QualifyAndInvite(sender)
    -- The recruit scanner's sweep has a /who out (#467): the quiet window does not nest, each would read the other's
    -- answer, and two at once is the server's "too fast". This one waits (the callers keep it).
    local RS = GuildOS.RecruitScanner
    if RS and RS._scanBusy then return false end
    -- Any /who in the last 6 s, ours, the scanner's, the player's or another addon's (#476): the server would say
    -- "too fast". This one waits too.
    if GuildOS.Compat.WhoWait() > 0 then return false end
    if self._whoBusy then
        -- one lookup at a time; drop extra concurrent triggers (cooldown will let them retry)
        return false
    end
    self._whoBusy = sender
    if not self._whoFrame then
        self._whoFrame = CreateFrame("Frame")
        self._whoFrame:SetScript("OnEvent", function() Recruitment:_OnWhoResult() end)
    end
    GuildOS.Compat.RegisterEvent(self._whoFrame, "WHO_LIST_UPDATE")
    GuildOS.Compat.SetWhoToUI(true)   -- results to the API, not the Social frame
    GuildOS.Compat.SendWho(GuildOS.Compat.WhoExact(sender))
    -- Timeout: /who is throttled; give it 6s then fail-safe.
    GuildOS.Compat.After(6, function()
        if Recruitment._whoBusy == sender then Recruitment:_FinishWho(sender, nil) end
    end)
end

function Recruitment:_OnWhoResult()
    local sender = self._whoBusy
    if not sender then return end
    local info
    if C_FriendList and C_FriendList.GetNumWhoResults then
        local n = C_FriendList.GetNumWhoResults() or 0
        for i = 1, n do
            local w = C_FriendList.GetWhoInfo(i)
            if w and w.fullName and (w.fullName:match("^([^-]+)") or w.fullName) == sender then
                info = { level = w.level, class = w.filename }
                break
            end
        end
    end
    self:_FinishWho(sender, info)
end

function Recruitment:_FinishWho(sender, info)
    if self._whoFrame then self._whoFrame:UnregisterEvent("WHO_LIST_UPDATE") end
    GuildOS.Compat.SetWhoToUI(false)
    self._whoBusy = nil
    -- A family job's /who (FamilyInvite): its job, taken here whatever the answer, never left for a later invite.
    local job = self._whoJob
    self._whoJob = nil
    local opts = job and job.name == sender and job.opts or nil
    if job and job.name == sender and not opts then return end   -- the job was taken by another officer meanwhile
    local cfg = GuildOS.db.recruitment.autoInvite
    -- Re-check cooldown/ban in case time passed.
    if GuildOS.BanList and (GuildOS.BanList:IsBanned(sender) or GuildOS.BanList:AllianceBansFor(sender)) then return end
    if self:_OnInviteCooldown(sender, serverNow()) then return end
    if info then
        if self:_PassesFilters(info, cfg) then self:_DoInvite(sender, opts) end
    else
        -- couldn't confirm → fail-safe
        if cfg.whoFallback == "invite" then self:_DoInvite(sender, opts) end
    end
end

----------------------------------------------------------------------
-- Initialize
----------------------------------------------------------------------
function Recruitment:Initialize()
    -- An officer whose rank arrived late may have started as a member: the member's popups stop
    -- here, or the officer's own would run beside them, twice the rate all session (issue #79).
    if self.memberTicker then self.memberTicker:Cancel(); self.memberTicker = nil end
    -- Ensure DB settings exist
    if not GuildOS.db.recruitment then
        GuildOS.db.recruitment = GuildOS:DeepCopy(self.DEFAULT_SETTINGS)
    end
    local r = GuildOS.db.recruitment
    -- Fill missing keys
    for k, v in pairs(self.DEFAULT_SETTINGS) do
        if r[k] == nil then
            if type(v) == "table" then
                r[k] = GuildOS:DeepCopy(v)
            else
                r[k] = v
            end
        end
    end

    -- Auto-invite config (fill missing keys the same way)
    r.autoInvite = r.autoInvite or {}
    for k, v in pairs(self.AUTOINVITE_DEFAULTS) do
        if r.autoInvite[k] == nil then
            r.autoInvite[k] = (type(v) == "table") and GuildOS:DeepCopy(v) or v
        end
    end
    self:_DropUnknownClasses(r.autoInvite.classes)
    self._inviteCd = {}
    self:_RegisterAutoInviteTests()

    -- Set default channels if empty
    if #r.channels == 0 then
        r.channels = { self:ChannelName("LookingForGroup") }
    end

    -- Set default message if empty
    if r.message == "" then
        local guildName = GetGuildInfo("player") or L["our guild"]
        r.message = guildName .. L[" is recruiting! All classes and roles welcome. Whisper me for info or invite!"]
    end

    -- Hook right-click menu for guild invite
    self:HookChatInvite()

    -- Set default welcome message if empty
    if r.welcomeMessage == "" then
        local guildName = GetGuildInfo("player") or L["our guild"]
        if r.discord ~= "" then
            r.welcomeMessage = string.format(L["Welcome to %s! Join our Discord: %s - Have fun!"], guildName, r.discord)
        else
            r.welcomeMessage = string.format(L["Welcome to %s - Have fun!"], guildName)
        end
    end
    -- The list of welcomes (#419): today's one is its first; nothing else changes for it.
    writeWelcomes(r, Recruitment.WelcomeList(r))

    -- Listen for new guild members joining
    self:RegisterWelcomeEvent()

    -- Listen for keyword whispers requesting an auto-invite
    self:RegisterAutoInviteEvent()

    -- Resume if was enabled
    if r.enabled and self:CanUseRecruitment() then
        self:StartAutoRecruit()
    end
end

----------------------------------------------------------------------
-- Permission check: is the player officer or above?
----------------------------------------------------------------------
function Recruitment:CanUseRecruitment()
    if not IsInGuild() then return false end
    local _, _, rankIndex = GetGuildInfo("player")
    if not rankIndex then return false end
    return rankIndex <= (GuildOS.db.recruitment.minRankIndex or 2) or CanGuildInvite()
end

----------------------------------------------------------------------
-- Start automatic recruitment
----------------------------------------------------------------------
function Recruitment:StartAutoRecruit()
    if not self:CanUseRecruitment() then
        GuildOS:Print(L["|cffFF4444You don't have permission to use recruitment.|r"])
        return false
    end
    -- /gos recruit on reaches here with the module switched off and its tab hidden (issue #84).
    if not GuildOS:IsFeatureEnabled("recruitment") then
        GuildOS:Print(L["The Recruitment module is off. Turn it on in Settings > Modules."])
        return false
    end

    local settings = GuildOS.db.recruitment
    settings.enabled = true

    -- Stop existing ticker
    if self.ticker then
        self.ticker:Cancel()
        self.ticker = nil
    end

    local interval = math.max(settings.interval, 60) -- minimum 60s safety

    -- NOTE: SendChatMessage("CHANNEL") requires a hardware event (Blizzard restriction).
    -- We show a clickable popup instead of sending automatically.
    self.ticker = GuildOS.Compat.NewTicker(interval, function() self:_OfficerTick() end)

    -- Show first popup after a short delay
    C_Timer.After(2, function() self:_OfficerTick() end)

     GuildOS:Print(string.format(L["Recruitment |cff4CFF4Cstarted|r - popup every %ds. Click to send!"], interval))
    -- Push the (now enabled) config to guild members so they can help spread it.
    self:BroadcastStatus(true)
    return true
end

-- One officer popup. With the module switched off it shows nothing, and the ticker stays: the
-- switch has no hook to start it again, so a stopped ticker would leave the tab saying ACTIVE
-- with no popup ever coming. Running silent, the next tick after the module is back shows
-- one (issue #84).
function Recruitment:_OfficerTick()
    if not GuildOS:IsFeatureEnabled("recruitment") then return end
    -- Inside a dungeon, raid or battleground with the quiet switch on: this tick shows nothing.
    if GuildOS:RecruitPopupQuietNow() then return end
    -- Never in combat, one popup at a time (audit B21).
    self:_QueueSendPopup()
end

-- Queues the send popup. Checked again when its turn comes: one queued outside and drawn after the
-- player went in stays closed.
function Recruitment:_QueueSendPopup()
    GuildOS:ShowWhenClear("recruitsend", function()
        if GuildOS:RecruitPopupQuietNow() then return nil end
        self:ShowSendPopup()
        return self.popupFrame
    end)
end

----------------------------------------------------------------------
-- Stop automatic recruitment
----------------------------------------------------------------------
function Recruitment:StopAutoRecruit()
    GuildOS.db.recruitment.enabled = false
    if self.ticker then
        self.ticker:Cancel()
        self.ticker = nil
    end
    if self.popupFrame then
        self.popupFrame:Hide()
    end
    -- Push the disabled state so members stop spreading it (newest wins).
    if GuildOS:IsOfficer() then self:BroadcastStatus(true) end
    GuildOS:Print(L["Recruitment |cffFF4444stopped|r."])
end

----------------------------------------------------------------------
-- Toggle recruitment
----------------------------------------------------------------------
function Recruitment:Toggle()
    if GuildOS.db.recruitment.enabled then
        self:StopAutoRecruit()
    else
        self:StartAutoRecruit()
    end
    return GuildOS.db.recruitment.enabled
end

----------------------------------------------------------------------
-- Broadcast recruitment status (class needs, discord, message) to all
-- guild members who have Guild OS installed.
----------------------------------------------------------------------
-- reassert=true re-pushes the CURRENT config with its EXISTING updatedAt (an
-- idempotent re-broadcast); reassert false/nil is a genuine edit and stamps
-- time() as the new "last content edit". Keeping the stamp on a re-push means
-- newest-wins never mistakes a re-broadcast for a newer edit, so a re-push can
-- refresh a stale member without ever clobbering a genuinely newer change.
function Recruitment:BroadcastStatus(quiet, reassert)
    if not GuildOS.CommSystem or not IsInGuild() then return end
    if not (GuildOS.IsOfficer and GuildOS:IsOfficer()) then return end
    -- An officer who changed guild mid-session still has the old guild's db, ad and rank threshold
    -- loaded: none of it goes to the new guild (#150).
    if not GuildOS:IsOnGuildDB() then return end
    local r = GuildOS.db.recruitment
    if not (reassert and r.updatedAt) then
        -- Genuine edit: stamp "last content edit", always past the last one, so two edits in one
        -- second (a rank picked twice) are still told apart by newest-wins.
        r.updatedAt = math.max(time(), (r.updatedAt or 0) + 1)
    end
    local payload = LibStub("GuildOS-LibSerialize"):Serialize({
        enabled    = r.enabled,
        discord    = r.discord or "",
        message    = r.message or "",
        channels   = r.channels or {},
        interval   = r.interval or 120,
        -- The highest rank (0 = GM) whose members post it; false, every rank (#150). Sent as false
        -- rather than left out: a client from before #150 leaves it out, and that means "unknown".
        maxRank    = r.postMaxRank or false,
        updatedBy  = GuildOS.Compat.PlayerName(),
        updatedAt  = r.updatedAt,
    })
    GuildOS.CommSystem:SendMessage("RI", payload)
    -- Mirror into the guild-synced slot so this account's own member-rank alts
    -- (they share the per-guild DB) get the ad immediately, with no round-trip.
    GuildOS.db.guildRecruitment = {
        enabled = r.enabled, discord = r.discord or "", message = r.message or "",
        channels = r.channels or {}, interval = r.interval or 120, maxRank = r.postMaxRank,
        updatedAt = r.updatedAt, updatedBy = GuildOS.Compat.PlayerName(),
    }
    if not quiet then GuildOS:Print(L["Recruitment status broadcast to guild members."]) end
end

----------------------------------------------------------------------
-- Member auto-send: opt-in ticker using guild-broadcast config
----------------------------------------------------------------------
function Recruitment:StartMemberRecruit(quiet)
    local info = GuildOS.db.guildRecruitment
    if not info or not info.message or info.message == "" then
        if not quiet then
            GuildOS:Print(L["|cffFF4444No recruitment data received yet. Ask an officer to broadcast.|r"])
        end
        return false
    end
    if self.memberTicker then self.memberTicker:Cancel() end
    local interval = math.max(info.interval or 120, 60)
    self.memberTicker = GuildOS.Compat.NewTicker(interval, function() Recruitment:_AutoTick() end)
    C_Timer.After(2, function() Recruitment:_AutoTick() end)
    if not quiet then
        GuildOS:Print(string.format(L["Recruitment |cff4CFF4Cstarted|r - popup every %ds. Click to send!"], interval))
    end
    return true
end

-- One tick of the member AUTO popup. Enforces the per-session cap so a member
-- can never be nagged into a Blizzard silence: after AUTO_SESSION_CAP popups it
-- self-pauses the ticker and says so once. The manual "Send Now" button calls
-- ShowSendPopup directly and never routes through here, so it is never capped.
function Recruitment:_AutoTick()
    -- The module switched off while the popups ran: nothing more, and the ticker goes quietly.
    -- The switch only refreshes the tabs, so this is where it is heard (issue #79).
    if not GuildOS:IsFeatureEnabled("recruitment") then
        if self.memberTicker then self.memberTicker:Cancel(); self.memberTicker = nil end
        return
    end
    if not self:_AutoShouldContinue(self._autoPopups or 0, self.AUTO_SESSION_CAP) then
        self._autoCapReached = true
        if self.memberTicker then self.memberTicker:Cancel(); self.memberTicker = nil end
        if self.popupFrame then self.popupFrame:Hide() end
        GuildOS:Print(L["Auto recruit paused for this session (limit reached). Re-enable it from the Recruitment tab."])
        return
    end
    -- Out of the guild, or past the officers' rank, since the ticker started: nothing to show, and no
    -- popup counted toward the session's cap (#150).
    if not self:MemberMayPost() then
        -- The guild's name missing for a moment (around a loading screen) is not a guild change:
        -- skip this tick, uncounted, and keep the ticker.
        if IsInGuild() and not GetGuildInfo("player") then return end
        return self:SyncMemberParticipation()
    end
    -- Inside a dungeon, raid or battleground with the quiet switch on: skipped, and not counted toward the cap.
    if GuildOS:RecruitPopupQuietNow() then return end
    self._autoPopups = (self._autoPopups or 0) + 1
    self:_QueueSendPopup()
end

function Recruitment:StopMemberRecruit()
    if self.memberTicker then
        self.memberTicker:Cancel()
        self.memberTicker = nil
    end
    if self.popupFrame then self.popupFrame:Hide() end
    GuildOS:Print(L["Recruitment |cffFF4444stopped|r."])
end

function Recruitment:IsMemberRecruitActive()
    return self.memberTicker ~= nil
end

----------------------------------------------------------------------
-- Guild-wide sharing + opt-in participation
--
-- The officer's config is relayed member-to-member (not just pushed once by
-- the officer), so alts and late-loggers reliably end up with it. Helping is
-- opt-in (#150): db.recruitParticipate is nil when the member has never touched
-- it, true once they said they help, and false when they turned it off; only
-- true posts. It was opt-out, and a player was asked to post an ad they never
-- chose to. The choice is remembered across sessions; the member turns it on and
-- off with the Auto-Send toggle in the Recruitment tab or the Dashboard's card.
----------------------------------------------------------------------

-- Re-share the guild's recruitment config in response to a sync REQUEST.
-- Officers send their own authoritative copy; members relay the cached one so
-- the ad reaches newcomers even when no officer is online.
function Recruitment:RespondToSync()
    if not GuildOS.CommSystem or not IsInGuild() then return end
    if not GuildOS:IsOnGuildDB() then return end   -- another guild's db: nothing of it is shared (#150)
    if GuildOS:IsOfficer() then
        local r = GuildOS.db.recruitment
        -- Re-assert the current ad REGARDLESS of enabled, so a stale-enabled
        -- member who pulls converges onto a later disable. reassert=true keeps
        -- the existing stamp: idempotent, and it can never roll a newer edit back.
        if r and r.updatedAt then self:BroadcastStatus(true, true) end
        return
    end
    local info = GuildOS.db.guildRecruitment
    -- Members relay the cached ad REGARDLESS of enabled so a disabled state
    -- still spreads member-to-member with no officer online. Gate on it being a
    -- real received ad, and carry its EXISTING updatedBy/updatedAt unchanged.
    if info and info.updatedAt and info.updatedBy and info.message and info.message ~= "" then
        local payload = LibStub("GuildOS-LibSerialize"):Serialize({
            enabled = info.enabled, discord = info.discord or "", message = info.message or "",
            channels = info.channels or {}, interval = info.interval or 120, maxRank = info.maxRank or false,
            updatedBy = info.updatedBy, updatedAt = info.updatedAt,
        })
        GuildOS.CommSystem:SendMessage("RI", payload)
    end
end

-- Apply an incoming config (direct officer broadcast OR a member relay).
--
-- Identity is bound to the comm ENVELOPE, never the payload body (the bug class
-- already fixed for ALT_LINK and SELF_ALT). Trust rule, all four required:
--   1. the message arrived over GUILD (channel arg from the addon event),
--   2. the CLAIMED author (info.updatedBy) is a current officer (attribution),
--   3. the envelope SENDER is a current guildmate (the officer, or a relayer),
--   4. it is not older than what we hold (newest-wins; a relay can't roll back).
--
-- Residual risk, accepted on purpose because we keep the member-to-member relay:
-- a malicious CURRENT guildmate can still forge info.updatedBy to a real
-- officer's name and push arbitrary content over GUILD. We cannot distinguish a
-- genuine relay from a forged one without a signature, and dropping the relay
-- would break the "config stays alive with no officer online" requirement. That
-- residual is capped by the Task 3 content policy on the receiving side
-- (sanitize + 30s send gap + per-session popup cap + 60s interval floor + the
-- consent popup), so a forged ad cannot silently spam or inject chat escapes
-- under a member's name. updatedBy is stored as the CLAIMED author, for display.
-- One more axis the content policy does NOT cover: newest-wins trusts the
-- payload updatedAt, so a forged FUTURE stamp would pin the ad and freeze out a
-- real officer's later edit (their time() stamp being smaller). We clamp
-- incomingAt to now + a small slack so a far-future value cannot outlast a
-- genuine update.
local FUTURE_SLACK = 300   -- accept at most 5 min of clock skew ahead of us
-- A rank limit off the wire: a whole rank index, 0 (GM) to 9, or none.
local function rankLimit(v)
    v = tonumber(v)
    if not v or v ~= math.floor(v) or v < 0 or v > 9 then return nil end
    return v
end

function Recruitment:ApplyIncoming(info, sender, channel)
    if type(info) ~= "table" then return end
    -- Only into this guild's own db: never the guildless one (a character who joined mid-session),
    -- nor another guild's (one who changed guild mid-session) (#150).
    if not GuildOS:IsOnGuildDB() then return end
    local claimedAuthor = (info.updatedBy and info.updatedBy ~= "" and info.updatedBy) or sender
    local claimedAuthorIsOfficer =
        (GuildOS.IsOfficerByName and GuildOS:IsOfficerByName(claimedAuthor)) or false
    local senderIsGuildmate = self:_IsGuildmate(sender)
    local incomingAt = math.min(tonumber(info.updatedAt) or 0, time() + FUTURE_SLACK)
    local cur = GuildOS.db.guildRecruitment
    local curAt = cur and cur.updatedAt or nil
    if not self:_AcceptConfig(channel, claimedAuthorIsOfficer, senderIsGuildmate, incomingAt, curAt) then
        return
    end
    GuildOS.db.guildRecruitment = {
        enabled   = info.enabled,
        discord   = info.discord or "",
        message   = info.message or "",
        channels  = info.channels or {},
        interval  = info.interval or 120,
        -- Left out, the relay came from a client before #150, which never kept it: the same ad (same
        -- stamp) keeps the limit it has; false is an officer's "every rank".
        maxRank   = (info.maxRank == nil and cur and incomingAt == curAt) and cur.maxRank or rankLimit(info.maxRank),
        updatedAt = incomingAt > 0 and incomingAt or time(),
        updatedBy = claimedAuthor,
    }
    if GuildOS.recruitmentPanelRefresh then GuildOS.recruitmentPanelRefresh() end
    self:SyncMemberParticipation()
end

-- The rank limit for members, as the officer's Recruitment panel moves it: every rank, then each
-- member rank in turn (an officer rank would leave no member, and the last rank is every rank), and
-- back. Sent to the guild only while this officer's recruiting is on, so picking a rank never turns a
-- running campaign off; otherwise it goes out with the next broadcast (#150). Returns the new limit.
function Recruitment:CyclePostMaxRank()
    local r = GuildOS.db.recruitment
    local n = (GuildControlGetNumRanks and GuildControlGetNumRanks()) or 0
    if n < 1 then n = 10 end
    local first = ((GuildOS.db.settings and GuildOS.db.settings.officerMaxRank) or 1) + 1
    local last = n - 2
    local nextLimit
    if r.postMaxRank == nil then nextLimit = first
    elseif r.postMaxRank + 1 <= last then nextLimit = r.postMaxRank + 1 end
    if nextLimit and nextLimit > last then nextLimit = nil end
    r.postMaxRank = nextLimit
    if r.enabled then self:BroadcastStatus(true) end
    return nextLimit
end

-- The limits CyclePostMaxRank goes through, in its order: nil (every rank), then each member rank. The
-- officer's Recruiting screen lists them in a select (#449). Returns a list of limits (nil first).
function Recruitment:PostMaxRankChoices()
    local n = (GuildControlGetNumRanks and GuildControlGetNumRanks()) or 0
    if n < 1 then n = 10 end
    local first = ((GuildOS.db.settings and GuildOS.db.settings.officerMaxRank) or 1) + 1
    local out = { false }
    for limit = first, n - 2 do out[#out + 1] = limit end
    return out
end

-- Set the members' rank limit to `limit` (nil or false: every rank), as CyclePostMaxRank does: sent to the
-- guild only while this officer's recruiting is on. Returns the limit.
function Recruitment:SetPostMaxRank(limit)
    GuildOS.db.recruitment.postMaxRank = limit or nil
    if GuildOS.db.recruitment.enabled then self:BroadcastStatus(true) end
    return GuildOS.db.recruitment.postMaxRank
end

-- Member opt-in choice (persisted). nil = never touched, true = helping,
-- false = turned off.
function Recruitment:SetParticipation(v)
    GuildOS.db.recruitParticipate = v
    if v ~= false then
        -- A manual re-enable clears any per-session auto-pause and popup count,
        -- so turning Auto-Send back on from the tab actually resumes popups.
        self._autoCapReached = false
        self._autoPopups = 0
    end
    self:SyncMemberParticipation()
end

-- Pure opt-in semantics for a stored choice: only an explicit true helps. It was
-- opt-out, and a player was asked to post an ad they never chose to (#150). Kept
-- separate so a self test pins the rule.
function Recruitment:_ParticipatingFrom(choice)
    return choice == true
end

-- Opt-in: a member helps once they said so.
function Recruitment:IsParticipating()
    return self:_ParticipatingFrom(GuildOS.db.recruitParticipate)
end

-- May this member post the guild's ad? In a guild, on its own db (a character with no guild
-- shares an account-wide fallback, where a guild's ad must never reach it), and within the rank
-- the officers chose (#150).
function Recruitment:MemberMayPost()
    if not GuildOS:IsOnGuildDB() then return false end
    local info = GuildOS.db.guildRecruitment
    local limit = info and rankLimit(info.maxRank)
    if not limit then return true end
    local _, _, rankIndex = GetGuildInfo("player")
    return rankIndex ~= nil and rankIndex <= limit
end

-- Reconcile the member popup ticker with the current guild config and the
-- stored choice. Safe to call repeatedly.
function Recruitment:SyncMemberParticipation()
    if GuildOS:IsOfficer() then return end   -- officers use their own flow
    local info = GuildOS.db.guildRecruitment
    local active = info and info.enabled and info.message and info.message ~= ""
    -- The module switched off in Settings skips InitParticipation, but an officer's ad still
    -- arrives and lands here: the ad is kept and relayed, the popups stay off (issue #79).
    if not active or not self:IsParticipating() or not GuildOS:IsFeatureEnabled("recruitment")
        or not self:MemberMayPost() then
        if self:IsMemberRecruitActive() then self:StopMemberRecruit() end
        return
    end
    -- Self-paused for the session after hitting the popup cap: stay stopped
    -- until the member manually re-enables (SetParticipation clears the flag),
    -- so a routine re-sync never re-nags a member who was already capped.
    if self._autoCapReached then return end
    if not self:IsMemberRecruitActive() then
        self:StartMemberRecruit(true)   -- quiet: no per-login "started" spam
    end
end

----------------------------------------------------------------------
-- Member-side setup — runs for EVERY player (unlike the officer-only
-- Initialize). Reconciles participation against the persisted/synced config on
-- login. Opt-in (#150): a member who said they help gets the recruit popup once
-- the guild is recruiting, within the rank the officers chose.
----------------------------------------------------------------------
function Recruitment:InitParticipation()
    C_Timer.After(15, function()
        if GuildOS.Recruitment then GuildOS.Recruitment:SyncMemberParticipation() end
    end)
end

----------------------------------------------------------------------
-- Which config drives the popup/send: officers post their own configured ad,
-- members post the guild-broadcast (relayed) copy. Returns the settings table
-- or nil.
----------------------------------------------------------------------
function Recruitment:_ActiveConfig()
    return GuildOS:IsOfficer() and GuildOS.db.recruitment or GuildOS.db.guildRecruitment
end

-- The post round's plan (#449): every configured channel once, whatever the case or the language it was saved in,
-- resolved against the channels the player is in. { targets = { { name, num } ... } in the saved order, one per
-- channel number; notJoined = { name ... } }.
function Recruitment:PostPlan(settings)
    local plan, seenName, seenNum = { targets = {}, notJoined = {} }, {}, {}
    for _, saved in ipairs(settings and settings.channels or {}) do
        local name, num = self:ResolveChannel(saved)
        local key = name:lower()
        if name ~= "" and not seenName[key] and not (num > 0 and seenNum[num]) then
            seenName[key] = true
            if num > 0 then
                seenNum[num] = true
                plan.targets[#plan.targets + 1] = { name = name, num = num }
            else
                plan.notJoined[#plan.notJoined + 1] = name
            end
        end
    end
    return plan
end

-- Configured channel names (once each), and how many of them the player has actually joined right now: with zero
-- joined there is nothing to post to.
-- The consent popup's channel line (#464, thanks Ley): WoW: Forever puts a player in a channel per zone, and the
-- whole list ran over the ad. Short names ("General - The Barrens" is General, LookingForGroup is LFG), each once,
-- the first CHANNEL_NAMES of them and "+N more" for the rest; the full list is the line's tooltip.
Recruitment.CHANNEL_NAMES = 3
Recruitment.CHANNEL_LINES = 2
Recruitment.CHANNEL_NAME_MAX = 16   -- letters of one name on the line
Recruitment.CHANNEL_LINE_H = 14   -- the line's 11pt font, one line
local SHORT_CHANNEL = { LookingForGroup = "LFG", LookingForGuild = "LFGuild" }

function Recruitment.ShortChannelName(name)
    local short = tostring(name or ""):gsub("%s+%-%s+.*$", "")
    return SHORT_CHANNEL[short] or short
end

function Recruitment.ChannelSummary(names)
    local shown, seen, rest = {}, {}, 0
    for _, n in ipairs(names or {}) do
        local short = Recruitment.ShortChannelName(n)
        if short ~= "" and not seen[short] then
            seen[short] = true
            -- A custom channel's name may be long: cut by letters, so three of them still fit the two lines.
            if GuildOS:Utf8Len(short) > Recruitment.CHANNEL_NAME_MAX then
                short = GuildOS:Utf8Head(short, Recruitment.CHANNEL_NAME_MAX - 1) .. "\226\128\166"
            end
            if #shown < Recruitment.CHANNEL_NAMES then shown[#shown + 1] = short else rest = rest + 1 end
        end
    end
    if #shown == 0 then return "-" end
    local line = table.concat(shown, ", ")
    if rest > 0 then line = line .. " " .. string.format(L["+%d more (channels)"], rest) end
    return line
end

function Recruitment:_ResolveChannels(settings)
    local names, joined = {}, 0
    local plan = self:PostPlan(settings)
    for _, t in ipairs(plan.targets) do
        names[#names + 1] = t.name
        joined = joined + 1
    end
    for _, n in ipairs(plan.notJoined) do names[#names + 1] = n end
    return names, joined
end

-- How many channel lines one key press or click may carry. Where the game wants a hardware event for a channel
-- line (Compat.NeedsHardware("channel"): WoW: Forever and retail, or as /gos debug probe invite measured it), the
-- maintainer saw a round post to the first channels and not to the last (#449): one line per key press there,
-- unless the probe heard a second line from the same key press come back. Elsewhere every channel at once.
-- One click posts in every channel (the maintainer, #449: the channel that stayed empty had dropped the line itself,
-- which the echo check now says; posting one channel per key press was not the cause and is gone).
function Recruitment:PostsPerClick()
    return math.huge
end

-- The consent popup's Post button: one click posts in every channel.
function Recruitment:PostButtonText()
    return L["Post"]
end

-- The line after a post round: "Sent to: [3] LookingForGroup, [4] Trade · Not joined: General · Waiting for a
-- key press: LookingForGuild", only the parts that apply. `round` = { posted = { {name, num} }, notJoined = { name },
-- waiting = { name }, iconsOnly = { name } }. Nil when nothing applies.
function Recruitment:RoundSummary(round)
    local parts = {}
    local function list(t, fmt)
        if t and #t > 0 then parts[#parts + 1] = string.format(fmt, table.concat(t, ", ")) end
    end
    local posted = {}
    for _, p in ipairs(round.posted or {}) do posted[#posted + 1] = string.format("[%d] %s", p.num, p.name) end
    list(posted, L["Sent to: %s"])
    list(round.notJoined, L["Not joined: %s"])
    list(round.iconsOnly, L["Only raid icons, which it hides: %s"])
    list(round.waiting, L["Waiting for a key press: %s"])
    list(round.throttled, L["Skipped, the server is limiting chat: %s"])
    if #parts == 0 then return nil end
    return table.concat(parts, " \194\183 ")
end

----------------------------------------------------------------------
-- Create the consent popup (one-time). Shows the actual target channel and the
-- message text so the member consents to real content, not a blind click.
----------------------------------------------------------------------
function Recruitment:CreatePopupFrame()
    if self.popupFrame then return end

    local C  = GuildOS.Colors
    local UI = GuildOS.UI
    local Kit = rawget(GuildOS, "Kit")
    local PAD, WIDTH = 14, 380
    local cw = WIDTH - PAD * 2

    -- A floating window (the mockup's .fw): the metal frame, the header with "Recruitment" in Cinzel gold
    -- and the round red close, the channel line and the ad on the dark body, Post and Not now in the footer.
    local f = CreateFrame("Frame", "GuildOSRecruitPopup", UIParent, "BackdropTemplate")
    f:SetSize(WIDTH, 150)
    f:SetPoint("TOP", UIParent, "TOP", 0, -80)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:Hide()
    local top
    if Kit then
        Kit:Dress(f, L["Recruitment"], { sub = "GuildOS" })
        Kit:Footer(f)
        top = Kit.HEADER_H + 10
    else
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = GuildOS.UI:Edge(f) })
        f:SetBackdropColor(0.082, 0.082, 0.105, 0.97)
        f:SetBackdropBorderColor(C.border.r, C.border.g, C.border.b, C.border.a)
        UI:StylePopup(f)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", function(self) self:StartMoving() end)
        f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
        local title = f:CreateFontString(nil, "OVERLAY")
        GuildOS:ApplyFont(title, 13)
        title:SetPoint("TOPLEFT", PAD, -12)
        title:SetTextColor(C.text.r, C.text.g, C.text.b)
        title:SetText("GuildOS  " .. L["Recruitment"])
        local close = UI:CreateCloseButton(f)
        close:SetPoint("TOPRIGHT", -6, -6)
        close:SetScript("OnClick", function() f:Hide() end)
        top = 38
    end
    f.top = top

    -- Target channel line.
    local channelLine = f:CreateFontString(nil, "OVERLAY")
    GuildOS:ApplyFont(channelLine, 11)
    channelLine:SetPoint("TOPLEFT", PAD, -top)
    channelLine:SetWidth(cw)
    channelLine:SetJustifyH("LEFT")
    -- A long list of channels (WoW: Forever's realm channels) wraps, and the ad below moves down with it rather
    -- than being drawn over (Discord, thanks Ley).
    channelLine:SetWordWrap(true)
    if channelLine.SetNonSpaceWrap then channelLine:SetNonSpaceWrap(true) end
    channelLine:SetTextColor(C.textSoft.r, C.textSoft.g, C.textSoft.b)
    -- Never past two lines (#464): the line names a few channels, the rest are "+N more", the whole list in the
    -- tooltip of the line.
    if channelLine.SetMaxLines then channelLine:SetMaxLines(Recruitment.CHANNEL_LINES) end
    f.channelLine = channelLine
    local channelHit = CreateFrame("Frame", nil, f)
    channelHit:SetPoint("TOPLEFT", channelLine, "TOPLEFT", 0, 0)
    channelHit:SetPoint("BOTTOMRIGHT", channelLine, "BOTTOMRIGHT", 0, 0)
    channelHit:EnableMouse(true)
    channelHit:SetScript("OnEnter", function(self)
        if not (GameTooltip and f.channelsFull and #f.channelsFull > 0) then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(L["Channels"], 1, 0.82, 0)
        for _, n in ipairs(f.channelsFull) do GameTooltip:AddLine(n, 1, 1, 1) end
        GameTooltip:Show()
    end)
    channelHit:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    f.channelHit = channelHit

    -- Message preview (wrapped; sized in ShowSendPopup), in the reading face on the window's light wash
    -- (the mockup's `.fw .msg`).
    local msgText = f:CreateFontString(nil, "OVERLAY")
    GuildOS:ApplyFont(msgText, 12, "reading")
    msgText:SetPoint("TOPLEFT", channelLine, "BOTTOMLEFT", 8, -12)
    msgText:SetWidth(cw - 16)
    msgText:SetJustifyH("LEFT")
    msgText:SetTextColor(C.text.r, C.text.g, C.text.b)
    f.msgText = msgText
    local wash = f:CreateTexture(nil, "BORDER")
    wash:SetTexture("Interface\\Buttons\\WHITE8x8")
    wash:SetVertexColor(1, 1, 1, 0.07)
    wash:SetPoint("TOPLEFT", msgText, "TOPLEFT", -8, 6)
    wash:SetPoint("BOTTOMRIGHT", msgText, "BOTTOMRIGHT", 8, -6)

    -- "Join a channel" hint, shown instead of a dead Postar when nothing is joined.
    local hint = f:CreateFontString(nil, "OVERLAY")
    GuildOS:ApplyFont(hint, 11)
    hint:SetWidth(cw)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(C.danger.r, C.danger.g, C.danger.b)
    hint:Hide()
    f.hint = hint

    -- Postar (the send): a hardware OnClick so SendChatMessage to a channel works.
    -- The popup's one action is its primary button, not a green fill (#371).
    local postBtn = UI:CreateButton(f.foot or f, L["Post"], 110, 24)
    UI:SetButtonVariant(postBtn, "primary")
    postBtn:SetScript("OnClick", function()
        Recruitment:DoSendRecruitmentMessage()
        f:Hide()
    end)
    f.postBtn = postBtn

    -- "Agora nao" / dismiss.
    local laterBtn = UI:CreateButton(f.foot or f, L["Not now"], 110, 24)
    laterBtn:SetScript("OnClick", function() f:Hide() end)
    f.laterBtn = laterBtn
    -- The footer lays the answers from the right, the post first; with no kit, centred as before.
    function f:LayButtons()
        if self.foot then
            self.foot:Lay(postBtn, laterBtn)
        else
            postBtn:ClearAllPoints()
            postBtn:SetPoint("BOTTOMRIGHT", self, "BOTTOM", -5, 14)
            laterBtn:ClearAllPoints()
            laterBtn:SetPoint("BOTTOMLEFT", self, "BOTTOM", 5, 14)
        end
    end
    f:LayButtons()

    self.popupFrame = f
end

----------------------------------------------------------------------
-- The popups that carry a click on WoW: Forever (issue #61), in the recruit popup's style:
-- a title, a line, a note, and two buttons whose OnClick is the hardware event the game wants.
----------------------------------------------------------------------
local function ActionPopup(title, y, okText, laterText)
    local C, UI = GuildOS.Colors, GuildOS.UI
    local Kit = rawget(GuildOS, "Kit")
    local PAD, WIDTH = 14, 380
    local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    f:SetSize(WIDTH, 120)
    f:SetPoint("TOP", UIParent, "TOP", 0, y)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:Hide()
    -- A floating window as the recruit popup (the mockup's .fw): the title in its header, the answers in its footer.
    local top
    if Kit then
        Kit:Dress(f, title, { sub = "GuildOS" })
        Kit:Footer(f)
        top = Kit.HEADER_H + 10
    else
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = GuildOS.UI:Edge(f) })
        f:SetBackdropColor(0.082, 0.082, 0.105, 0.97)
        f:SetBackdropBorderColor(C.border.r, C.border.g, C.border.b, C.border.a)
        UI:StylePopup(f)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", function(self) self:StartMoving() end)
        f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); self.moved = true end)
        local t = f:CreateFontString(nil, "OVERLAY")
        GuildOS:ApplyFont(t, 13)
        t:SetPoint("TOPLEFT", PAD, -12)
        t:SetTextColor(C.text.r, C.text.g, C.text.b)
        t:SetText("GuildOS  " .. title)
        top = 38
    end

    f.line = f:CreateFontString(nil, "OVERLAY")
    GuildOS:ApplyFont(f.line, 12)
    f.line:SetPoint("TOPLEFT", PAD, -top)
    f.line:SetWidth(WIDTH - PAD * 2)
    f.line:SetJustifyH("LEFT")
    f.line:SetTextColor(C.text.r, C.text.g, C.text.b)

    f.note = f:CreateFontString(nil, "OVERLAY")
    GuildOS:ApplyFont(f.note, 11, "reading")
    f.note:SetPoint("TOPLEFT", f.line, "BOTTOMLEFT", 0, -6)
    f.note:SetWidth(WIDTH - PAD * 2)
    f.note:SetJustifyH("LEFT")
    f.note:SetTextColor(C.textSoft.r, C.textSoft.g, C.textSoft.b)

    f.okBtn = UI:CreateButton(f.foot or f, okText, 130, 24)
    UI:SetButtonVariant(f.okBtn, "primary")   -- the click the popup carries, not a green fill (#371)
    f.laterBtn = UI:CreateButton(f.foot or f, laterText, 130, 24)
    if f.foot then
        f.foot:Lay(f.okBtn, f.laterBtn)
    else
        f.okBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -5, 12)
        f.laterBtn:SetPoint("BOTTOMLEFT", f, "BOTTOM", 5, 12)
    end
    -- Grow to the text, like the recruit popup: the note is the line the click posts.
    local footH = Kit and Kit.FOOT_H or 50
    function f:Fit()
        self:SetHeight(top + self.line:GetStringHeight() + 6 + self.note:GetStringHeight() + 14 + footH)
    end
    return f
end

function Recruitment:ShowWelcomePopup()
    local f = self.welcomePopup
    if not f then
        -- Below the recruit popup (TOP -80), which grows with a long ad.
        f = ActionPopup(L["Welcome"], -300, L["Send welcome"], L["Dismiss"])
        f.okBtn:SetScript("OnClick", function() Recruitment:SendPendingWelcome(); f:Hide() end)
        f.laterBtn:SetScript("OnClick", function() Recruitment:DismissPendingWelcome(); f:Hide() end)
        self.welcomePopup = f
    end
    local list = self._pendingWelcomes or {}
    if #list == 0 then f:Hide() return end
    f.line:SetText(string.format(L["|cffFFFFFF%s|r joined the guild."], table.concat(list, ", ")))
    local back = self:BackInfo(list)
    f.note:SetText(Recruitment.FillWelcome(self:WelcomeMessage(back) or "", list, back))
    f:Fit()
    f:Show()
    self:_ClaimShown(list)
end

-- The claim goes out once the popup is on screen, never while it waits in a queue (combat, another popup): an older
-- officer's client stands down for it, so it must mean somebody really has the welcome in front of them. Once per
-- member on this client.
function Recruitment:_ClaimShown(list)
    self._claimSent = self._claimSent or {}
    for _, name in ipairs(list or {}) do
        local k = Recruitment.StableName(name)
        if k ~= "" and not self._claimSent[k] then
            self._claimSent[k] = true
            if GuildOS.CommSystem then
                GuildOS.CommSystem:SendMessage(GuildOS.CommSystem.MSG_TYPES.WELCOME_CLAIM, name, nil, "ALERT")
            end
        end
    end
end

----------------------------------------------------------------------
-- Show the consent popup, populated from the active config.
----------------------------------------------------------------------
function Recruitment:ShowSendPopup()
    if InCombatLockdown() then return end
    -- Nobody is asked to post a guild's ad outside it, nor a member past the rank the officers chose (#150).
    if not GuildOS:IsOnGuildDB() then return end
    if not GuildOS:IsOfficer() and not self:MemberMayPost() then return end

    -- Officers use their own config; members use the guild-broadcast config.
    local settings = self:_ActiveConfig()
    if GuildOS:IsOfficer() then
        if not settings or not settings.enabled then return end
    else
        if not settings or not settings.enabled or not settings.message or settings.message == "" then return end
    end
    local raw = settings.message
    if not raw or raw == "" then return end

    self:CreatePopupFrame()
    local f = self.popupFrame
    local PAD = 14

    -- Channel line: a few short names and "+N more", the whole list on hover (#464).
    local names, joined = self:_ResolveChannels(settings)
    f.channelsFull = names
    f.channelLine:SetText(string.format(L["Post to channel: %s"], self.ChannelSummary(names)))

    -- Message preview == exactly what DoSendRecruitmentMessage will post (same
    -- source, same sanitize, same MSG_MAX cap), so the member consents to the
    -- real content with no hidden tail (a channel that hides raid icons gets it without
    -- their codes, issue #64). The frame auto-sizes to the wrapped text.
    local full = GuildOS:SanitizeUserText(raw, self.MSG_MAX)
    f.msgText:SetText("\"" .. full .. "\"")

    -- Layout: size the frame to the wrapped channel line and message, then the button row (or the join-channel
    -- hint if nothing is joined). Once now and once more a frame after Show (#464): a font string measured before
    -- the game has laid its text out says 0 or 1 line, and the window then never grew to hold the ad.
    local function lay()
        -- The channel line: at least one line, never more than CHANNEL_LINES, and its height set, so the ad
        -- anchored under it moves with it.
        local lineH = self.CHANNEL_LINE_H
        local chH = math.min(math.max(f.channelLine:GetStringHeight() or lineH, lineH), lineH * self.CHANNEL_LINES)
        f.channelLine:SetHeight(chH)
        local y = (f.top or 38) + chH + 12 + math.max(f.msgText:GetStringHeight() or 14, 14) + 16
        if joined == 0 then
            f.hint:ClearAllPoints()
            f.hint:SetPoint("TOPLEFT", PAD, -y)
            f.hint:SetText(L["Join a channel to post the recruitment message."])
            f.hint:Show()
            y = y + math.max(f.hint:GetStringHeight() or 14, 14) + 12
            f.postBtn:Hide()
        else
            f.hint:Hide()
            f.postBtn:Show()
        end
        -- Where a click carries one channel line, the button says which of how many it posts (#449).
        if f.postBtn.label then f.postBtn.label:SetText(self:PostButtonText(joined)) end
        f:LayButtons()
        f:SetHeight(y + (f.foot and rawget(GuildOS, "Kit") and GuildOS.Kit.FOOT_H or 40))
    end
    lay()
    f:Show()
    C_Timer.After(0, function() if f:IsShown() then lay() end end)

    -- Auto-hide after 30s if not acted on.
    C_Timer.After(30, function()
        if self.popupFrame and self.popupFrame:IsShown() then
            self.popupFrame:Hide()
        end
    end)
end

----------------------------------------------------------------------
-- Actually send the message (called from the Postar button = hardware event).
----------------------------------------------------------------------
function Recruitment:DoSendRecruitmentMessage()
    if not IsInGuild() then return end

    -- The server said "throttled" a moment ago: nothing goes until it has had its few seconds.
    if self:_Throttled() then
        GuildOS:Print("|cffFF9900" .. L["The server is limiting your chat lines. Wait a few seconds and click Post again."] .. "|r")
        return
    end
    -- Min send gap: refuse a send too soon after the last one. Covers reflexive
    -- rapid clicking and any forged low interval. Silent no-op when throttled.
    if not self:_CanSendNow(self._lastSendAt, GetTime(), self.SEND_MIN_GAP) then return end

    -- Officers use their own config; members use the guild-broadcast config.
    local settings = self:_ActiveConfig()
    if not settings then
        GuildOS:Print(L["|cffFF4444No recruitment data. Ask an officer to broadcast.|r"])
        return
    end
    local msg = settings.message
    if not msg or msg == "" then
        GuildOS:Print(L["|cffFF4444No recruitment message set.|r"])
        return
    end
    -- Sanitize before it ever reaches a public channel under the player's name:
    -- strip chat escapes (textures / unterminated colour / fake links) and cap
    -- at the SendChatMessage limit. Officer and member paths alike. Same cap the
    -- consent popup previewed, so the member posts exactly what they saw (minus raid-icon
    -- codes where the channel would show them as text, issue #64).
    msg = GuildOS:SanitizeUserText(msg, self.MSG_MAX)
    if msg == "" then
        GuildOS:Print(L["|cffFF4444No recruitment message set.|r"])
        return
    end

    self:PostRound(settings, msg)
end

-- The key of a channel's ad waiting in the officer action queue.
local function adKey(name) return "recruitAd:" .. tostring(name):lower() end

-- Posts `msg` to one resolved channel, raid icons left out where the server hides them (issue #64). "posted",
-- "icons" (nothing left to post there) or false (the game would not take it).
function Recruitment:_PostTo(name, num, msg)
    local text = GuildOS.Compat.ChannelHidesRaidIcons(name, num) and self:_StripRaidIcons(msg) or msg
    if text == "" then return "icons" end
    return GuildOS.Compat.SendChannelMessage(text, num) and "posted" or false
end

-- One post round, from a key press or a click. Every channel at once where one click may carry them all; else the
-- first now and each of the rest in the officer action queue, one per key press of its binding or click of its
-- toast ("Press [key] to post the ad in LookingForGuild · 2 more"). Ends with the round's line (RoundSummary).
function Recruitment:PostRound(settings, msg)
    local plan = self:PostPlan(settings)
    local AQ = GuildOS.ActionQueue
    -- A new round replaces what an older one left waiting.
    if AQ then
        for _, key in ipairs(self._queuedAds or {}) do AQ:Remove(key) end
    end
    self._queuedAds = {}
    self:_WatchThrottle()
    local targets, notJoined = plan.targets, plan.notJoined
    local per = self:PostsPerClick()
    if not AQ then per = math.huge end
    local round = { posted = {}, notJoined = notJoined, waiting = {}, iconsOnly = {}, throttled = {}, msg = msg }
    local went = 0
    for _, t in ipairs(targets) do
        if self:_Throttled() then
            -- The server said "throttled" during the round: the rest are skipped and said, not hammered.
            round.throttled[#round.throttled + 1] = t.name
        elseif went >= per then
            round.waiting[#round.waiting + 1] = t.name
        else
            local r = self:_PostTo(t.name, t.num, msg)
            if r == "posted" then
                went = went + 1
                round.posted[#round.posted + 1] = t
            elseif r == "icons" then
                round.iconsOnly[#round.iconsOnly + 1] = t.name
            end
        end
    end
    for _, name in ipairs(round.waiting) do self:_QueueAd(name, msg) end
    self:_FinishRound(round, false)
    return round
end

-- A channel's ad waiting in the officer action queue for a key press or a click of its toast.
function Recruitment:_QueueAd(name, msg)
    local AQ = GuildOS.ActionQueue
    if not AQ then return end
    local key = adKey(name)
    for _, k in ipairs(self._queuedAds) do if k == key then return end end
    self._queuedAds[#self._queuedAds + 1] = key
    AQ:Add({
        kind = "channel", key = key, name = name, verb = L["post the ad in"],
        run = function() return Recruitment:_PostQueued(name, msg) end,
    })
end

-- The server's "throttled" answer (a channel notice, or the chat error): THROTTLE_HOLD seconds without a channel line.
Recruitment.THROTTLE_HOLD = 10
function Recruitment:_Throttled()
    return self._throttledAt ~= nil and GetTime() - self._throttledAt < self.THROTTLE_HOLD
end

function Recruitment:_OnThrottle()
    self._throttledAt = GetTime()
end

function Recruitment:_WatchThrottle()
    if self._throttleFrame or not CreateFrame then return end
    local f = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_CHANNEL_NOTICE")
    GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_SYSTEM")
    f:SetScript("OnEvent", function(_, event, text)
        if GuildOS.Compat.IsSecret(text) then return end
        if (event == "CHAT_MSG_CHANNEL_NOTICE" and text == "THROTTLED")
            or (event == "CHAT_MSG_SYSTEM" and type(_G.ERR_CHAT_THROTTLED) == "string" and text == _G.ERR_CHAT_THROTTLED) then
            Recruitment:_OnThrottle()
        end
    end)
    self._throttleFrame = f
end

-- A queued channel's turn, from the key press or the click that runs it: resolved again (the player may have left
-- it, or its number changed), posted, and the line says what is left.
function Recruitment:_PostQueued(name, msg)
    local real, num = self:ResolveChannel(name)
    local round = { posted = {}, notJoined = {}, waiting = {}, iconsOnly = {} }
    local key = adKey(name)
    for i, k in ipairs(self._queuedAds or {}) do
        if k == key then table.remove(self._queuedAds, i) break end
    end
    if self:_Throttled() then
        -- Not now: said, and left (a channel that will not take it is not insisted on).
        round.throttled = { name }
        self:_FinishRound(round, true)
        return false
    end
    local r = num > 0 and self:_PostTo(real, num, msg)
    if r == "posted" then
        round.posted[1] = { name = real, num = num }
    elseif r == "icons" then
        round.iconsOnly[1] = real
    elseif num == 0 then
        round.notJoined[1] = real
    end
    local AQ = GuildOS.ActionQueue
    for _, item in ipairs(AQ and AQ._state and AQ._state.items or {}) do
        if item.kind == "channel" and tostring(item.key):find("^recruitAd:") and item.key ~= key then
            round.waiting[#round.waiting + 1] = item.name
        end
    end
    round.msg = msg
    self:_FinishRound(round, true)
    return r == "posted"
end

-- The game takes a channel line and may still not show it (a channel's moderator muted the player, a server spam
-- filter, a channel that only some may speak in): nothing says so. Each post waits for its own line to come back on
-- CHAT_MSG_CHANNEL; one that has not after ECHO_WAIT seconds is said to have been dropped (#449).
Recruitment.ECHO_WAIT = 5
function Recruitment:_WatchEcho(posted)
    if not (CreateFrame and GuildOS.Compat.After) then return end
    self._echo = self._echo or {}
    local watch = {}
    for _, p in ipairs(posted or {}) do
        watch[#watch + 1] = p
        self._echo[p.num] = { name = p.name, seen = false }
    end
    if #watch == 0 then return end
    if not self._echoFrame then
        local f = CreateFrame("Frame")
        GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_CHANNEL")
        f:SetScript("OnEvent", function(_, _, _, sender, _, _, _, _, _, num)
            local e = Recruitment._echo and Recruitment._echo[tonumber(num) or -1]
            if not e or e.seen then return end
            if GuildOS.Compat.IsSecret and GuildOS.Compat.IsSecret(sender) then return end
            local me = GuildOS.Compat.PlayerName and GuildOS.Compat.PlayerName()
            if me and GuildOS.SenderName and GuildOS:SenderName(sender) == me then e.seen = true end
        end)
        self._echoFrame = f
    end
    GuildOS.Compat.After(self.ECHO_WAIT, function()
        local dropped = {}
        for _, p in ipairs(watch) do
            local e = Recruitment._echo[p.num]
            if e and not e.seen then
                dropped[#dropped + 1] = string.format("[%d] %s", p.num, p.name)
            end
            Recruitment._echo[p.num] = nil
        end
        if #dropped > 0 then
            -- A channel that would not show it (Trade outside a city, a muted channel, the flood limit): said once,
            -- never insisted on (#449: the maintainer's "accept the errors and just say so").
            GuildOS:Print("|cffFF9900" .. string.format(L["Not shown in: %s"], table.concat(dropped, ", ")) .. "|r")
        end
    end)
end

-- The round's bookkeeping and its line. A queued channel's post counts as part of its round, not a new send.
function Recruitment:_FinishRound(round, queued)
    self:_WatchEcho(round.posted, round.msg)
    if #round.posted > 0 and not queued then
        self._lastSendAt = GetTime()
        self.lastSend = GetTime()
        if GuildOS.RecruitEngagement then GuildOS.RecruitEngagement:RecordPost() end
    end
    local line = self:RoundSummary(round)
    if line then GuildOS:Print(line) end
    if #round.posted == 0 and #round.waiting == 0 and #(round.throttled or {}) == 0 and not queued then
        if #round.iconsOnly > 0 then
            GuildOS:Print(L["|cffFF4444The message is only raid icons, which this channel does not show: nothing posted.|r"])
        else
            GuildOS:Print(L["|cffFF4444No valid channels found. Join a channel first.|r"])
        end
    end
end

----------------------------------------------------------------------
-- Right-click guild invite (slash command based - no dropdown hook to avoid taint)
-- Usage: /gos invite PlayerName
----------------------------------------------------------------------
function Recruitment:HookChatInvite()
    -- No dropdown hooks - they cause taint errors.
    -- Guild invite is available via /gos invite <name>
end

----------------------------------------------------------------------
-- Slash command handler
----------------------------------------------------------------------
function Recruitment:HandleCommand(args)
    local cmd = args[1]
    -- The settings exist once an officer's client has started recruitment; a member's never
    -- has, and every branch below but `invite` reads them.
    if not GuildOS.db.recruitment and cmd and cmd ~= "invite" then
        GuildOS:Print(GuildOS:IsFeatureEnabled("recruitment") and L["Recruitment settings are available to officers after login."]
            or L["The Recruitment module is off. Turn it on in Settings > Modules."])
        return
    end

    if cmd == "on" or cmd == "start" then
        self:StartAutoRecruit()
    elseif cmd == "off" or cmd == "stop" then
        self:StopAutoRecruit()
    elseif cmd == "msg" or cmd == "message" then
        table.remove(args, 1)
        local newMsg = table.concat(args, " ")
        local problem = newMsg ~= "" and Recruitment.ChatTextProblem(newMsg)
        if problem then
            GuildOS:Print(problem)
        elseif newMsg and newMsg ~= "" then
            GuildOS.db.recruitment.message = newMsg
            GuildOS:Print(L["Recruitment message set to: |cffFFFFFF"] .. newMsg .. "|r")
        else
            GuildOS:Print(L["Current message: |cffFFFFFF"] .. (GuildOS.db.recruitment.message or L["(empty)"]) .. "|r")
        end
    elseif cmd == "interval" then
        local secs = tonumber(args[2])
        if secs and secs >= 60 then
            GuildOS.db.recruitment.interval = secs
            GuildOS:Print(string.format(L["Recruitment interval set to |cffFFFFFF%ds|r."], secs))
            -- Restart if active. StartAutoRecruit replaces the ticker itself: going through
            -- StopAutoRecruit would switch the guild's recruitment off (enabled = false, a
            -- disabled ad broadcast) whenever the start then refused, as with the module off.
            if GuildOS.db.recruitment.enabled then
                -- With the module off the start refuses, so the silent ticker takes the new
                -- period here, or it would come back on at the old one.
                if self.ticker and not GuildOS:IsFeatureEnabled("recruitment") then
                    self.ticker:Cancel()
                    self.ticker = GuildOS.Compat.NewTicker(secs, function() self:_OfficerTick() end)
                end
                self:StartAutoRecruit()
            end
        else
            GuildOS:Print(L["Usage: /guildos recruit interval <seconds> (min 60)"])
        end
    elseif cmd == "channel" then
        local action = args[2]
        local chName = args[3]
        if action == "add" and chName then
            if self:AddChannel(GuildOS.db.recruitment.channels, chName) then
                GuildOS:Print(L["Added channel: |cffFFFFFF"] .. chName .. "|r")
            else
                GuildOS:Print(L["Already posting to: |cffFFFFFF"] .. chName .. "|r")
            end
        elseif action == "remove" and chName then
            if self:RemoveChannel(GuildOS.db.recruitment.channels, chName) then
                GuildOS:Print(L["Removed channel: |cffFFFFFF"] .. chName .. "|r")
            else
                GuildOS:Print(L["Channel not found: "] .. chName)
            end
        elseif action == "list" then
            local list = table.concat(GuildOS.db.recruitment.channels, ", ")
            GuildOS:Print(L["Channels: |cffFFFFFF"] .. (list ~= "" and list or L["(none)"]) .. "|r")
        else
            GuildOS:Print(L["Usage: /guildos recruit channel <add|remove|list> [name]"])
        end
    elseif cmd == "status" then
        local s = GuildOS.db.recruitment
        local status = s.enabled and L["|cff4CFF4CON|r"] or L["|cffFF4444OFF|r"]
        local wStatus = s.welcomeEnabled and L["|cff4CFF4CON|r"] or L["|cffFF4444OFF|r"]
        GuildOS:Print(L["--- Recruitment Status ---"])
        GuildOS:Print(L["Active: "] .. status)
        GuildOS:Print(string.format(L["Interval: |cffFFFFFF%ds|r"], s.interval))
        GuildOS:Print(L["Channels: |cffFFFFFF"] .. table.concat(s.channels, ", ") .. "|r")
        GuildOS:Print(L["Message: |cffFFFFFF"] .. s.message .. "|r")
        GuildOS:Print(L["Welcome: "] .. wStatus)
        -- The list this client welcomes with: its own, when it has one.
        local inUse = Recruitment:EditableWelcomes()
        GuildOS:Print(L["Welcome msg: |cffFFFFFF"] .. (inUse[1] or "") .. "|r")
        if Recruitment:UsesOwnWelcomes() then GuildOS:Print(L["(your own messages, not shared)"]) end
        local more = #inUse - 1
        if more > 0 then GuildOS:Print(string.format(L["(+%d more, one drawn at random each time)"], more)) end
        GuildOS:Print(L["Discord: |cffFFFFFF"] .. s.discord .. "|r")
    elseif cmd == "welcome" then
        local sub = args[2]
        if sub == "on" then
            GuildOS.db.recruitment.welcomeEnabled = true
            Recruitment:WelcomeChanged()
            GuildOS:Print(L["Welcome message |cff4CFF4Cenabled|r."])
        elseif sub == "off" then
            GuildOS.db.recruitment.welcomeEnabled = false
            Recruitment:WelcomeChanged()
            GuildOS:Print(L["Welcome message |cffFF4444disabled|r."])
        elseif sub == "why" then
            local list = Recruitment._skips or {}
            if #list == 0 then
                GuildOS:Print(L["No welcome was skipped on this client since login."])
            else
                GuildOS:Print(L["Why the welcome did not come from this client (newest first):"])
                for _, e in ipairs(list) do
                    GuildOS:Print("  " .. GuildOS:DateText(e.at, " %H:%M") .. "  " .. Recruitment.SkipText(e))
                end
            end
        elseif sub == "msg" then
            table.remove(args, 1)
            table.remove(args, 1)
            local newMsg = table.concat(args, " ")
            local problem = newMsg ~= "" and Recruitment.ChatTextProblem(newMsg)
            if problem then
                GuildOS:Print(problem)
            elseif newMsg and newMsg ~= "" then
                -- Refused (the guild's list, by a rank that may not change it, or the list full): said, not claimed.
                local ok, why = Recruitment:SetWelcome(1, newMsg)
                if ok then
                    GuildOS:Print(L["Welcome message set to: |cffFFFFFF"] .. newMsg .. "|r")
                else
                    GuildOS:Print(why or L["The welcome message was not changed."])
                end
            else
                GuildOS:Print(L["Current: |cffFFFFFF"] .. (Recruitment:EditableWelcomes()[1] or "") .. "|r")
            end
        else
            GuildOS:Print(L["Usage: /guildos recruit welcome <on|off|msg|why> [text]"])
        end
    elseif cmd == "discord" then
        local link = args[2]
        if link and link ~= "" then
            GuildOS.db.recruitment.discord = link
            Recruitment:WelcomeChanged()
            GuildOS:Print(L["Discord link set to: |cffFFFFFF"] .. link .. "|r")
        else
            GuildOS:Print(L["Discord: |cffFFFFFF"] .. GuildOS.db.recruitment.discord .. "|r")
        end
    elseif cmd == "invite" then
        -- The whole name: on WoW: Forever "/gos recruit invite Chehul Costa" is one player (audit M14).
        local target = args[2] and strtrim(table.concat(args, " ", 2)) or nil
        if target and target ~= "" then
            if not CanGuildInvite() then
                GuildOS:Print(L["|cffFF4444You don't have permission to invite.|r"])
                return
            end
            local function invite()
                if GuildOS.Compat.GuildInvite(target) then
                    if GuildOS.RecruitEngagement then GuildOS.RecruitEngagement:RecordInvite(target) end
                    GuildOS:Print(L["Guild invite sent to |cffFFFFFF"] .. target .. "|r.")
                end
            end
            -- The alliance has banned them: the officer reads why first (#408).
            local BL = GuildOS.BanList
            if not (BL and BL.HoldInvite and BL:HoldInvite(target, invite)) then invite() end
        else
            GuildOS:Print(L["Usage: /guildos recruit invite <PlayerName>"])
        end
    elseif cmd == "autoinvite" or cmd == "ai" then
        table.remove(args, 1)
        Recruitment:HandleAutoInviteCommand(args)
    else
        GuildOS:Print(L["|cffFFD700Recruitment commands:|r"])
        GuildOS:Print("  /guildos recruit on/off")
        GuildOS:Print("  /guildos recruit status")
        GuildOS:Print("  /guildos recruit msg <text>")
        GuildOS:Print("  /guildos recruit interval <seconds>")
        GuildOS:Print("  /guildos recruit channel add/remove/list <name>")
        GuildOS:Print("  /guildos recruit welcome on/off/msg <text>")
        GuildOS:Print("  /guildos recruit discord <link>")
        GuildOS:Print("  /guildos recruit invite <PlayerName>")
    end
end

----------------------------------------------------------------------
-- Auto-invite command handler
----------------------------------------------------------------------
function Recruitment:HandleAutoInviteCommand(args)
    local cfg = GuildOS.db.recruitment and GuildOS.db.recruitment.autoInvite
    if not cfg then
        GuildOS:Print(L["Auto-invite is available to officers after login."])
        return
    end
    local sub = args[1]
    if sub == "on" then
        cfg.enabled = true
        GuildOS:Print(L["Auto-invite |cff4CFF4Cenabled|r (keyword: |cffFFFFFF"] .. cfg.keyword .. "|r).")
    elseif sub == "off" then
        cfg.enabled = false
        GuildOS:Print(L["Auto-invite |cffFF4444disabled|r."])
    elseif sub == "keyword" then
        local kw = args[2] and self:SetAutoInviteKeyword(cfg, args[2])
        if kw then
            GuildOS:Print(L["Auto-invite keyword set to |cffFFFFFF"] .. kw .. "|r.")
        elseif args[2] then
            GuildOS:Print(string.format(L["A keyword is one word of up to %d characters."], self.KEYWORD_MAX))
        else
            GuildOS:Print(L["Current keyword: |cffFFFFFF"] .. cfg.keyword .. "|r.")
        end
    elseif sub == "minlevel" then
        local n = self:SetAutoInviteMinLevel(cfg, args[2])
        if n then
            GuildOS:Print(string.format(L["Auto-invite min level set to |cffFFFFFF%d|r."], n))
        else
            GuildOS:Print(string.format(L["Usage: /gos autoinvite minlevel <0-%d>"], GuildOS.Client.maxLevel))
        end
    elseif sub == "class" then
        local op, cls = args[2], args[3]
        if op == "clear" then
            cfg.classes = {}
            GuildOS:Print(L["Auto-invite class filter cleared."])
        elseif (op == "add" or op == "remove") and cls then
            if self:SetAutoInviteClass(cfg, cls, op == "add") then
                GuildOS:Print(L["Auto-invite class filter updated."])
            else
                GuildOS:Print(L["Unknown class: "] .. cls .. " (" .. table.concat(self.CLASSES, ", ") .. ")")
            end
        else
            GuildOS:Print(L["Usage: /gos autoinvite class <add|remove|clear> <CLASS>"])
        end
    elseif sub == "fallback" then
        if self:SetAutoInviteFallback(cfg, args[2]) then
            GuildOS:Print(L["When /who cannot confirm a player: |cffFFFFFF"] .. cfg.whoFallback .. "|r")
        else
            GuildOS:Print(L["Usage: /gos autoinvite fallback <skip|invite>"])
        end
    else
        local st = cfg.enabled and L["|cff4CFF4CON|r"] or L["|cffFF4444OFF|r"]
        local classes = {}
        for _, c in ipairs(self.CLASSES) do
            if cfg.classes[c] then classes[#classes + 1] = c end
        end
        GuildOS:Print(L["Auto-invite: "] .. st .. L[" · keyword: |cffFFFFFF"] .. cfg.keyword ..
            L["|r · min level: |cffFFFFFF"] .. tostring(cfg.minLevel) .. "|r · " .. L["classes: "] ..
            (#classes > 0 and table.concat(classes, ", ") or L["any"]) .. " · " .. L["unconfirmed: "] .. cfg.whoFallback)
        GuildOS:Print(L["Usage: /gos autoinvite <on|off|keyword|minlevel|class|fallback|status>"])
        GuildOS:Print(string.format(L["Also in the %s tab, under %s."], L["Recruitment"], L["Recruiting"]))
    end
end

----------------------------------------------------------------------
-- Welcome message for new guild members
----------------------------------------------------------------------
function Recruitment:RegisterWelcomeEvent()
    -- Track guild roster to detect new joins
    self._knownMembers = {}
    self._rosterReady = false
    self._welcomedRecently = {}
    self._welcomeIntents   = {}  -- [memberName] = { [officerName] = true, ... }

    -- Build initial roster snapshot
    local function SnapshotRoster()
        local members = {}
        local numMembers = GetNumGuildMembers() or 0
        for i = 1, numMembers do
            local fullName = GetGuildRosterInfo(i)
            if fullName then
                local shortName = fullName:match("^([^-]+)") or fullName
                members[shortName] = true
            end
        end
        return members
    end

    -- Initialize roster snapshot after a delay (guild data needs to load)
    C_Timer.After(8, function()
        Recruitment._knownMembers = SnapshotRoster()
        Recruitment._rosterReady = true
    end)

    local frame = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(frame, "CHAT_MSG_SYSTEM")
    GuildOS.Compat.RegisterEvent(frame, "CHAT_MSG_GUILD")
    frame:SetScript("OnEvent", function(_, event, msg, author)
        if GuildOS.Compat.IsSecret(msg) then   -- chat in lockdown: nothing readable
            if event == "CHAT_MSG_SYSTEM" then
                local now = serverNow()
                if now - (Recruitment._secretSkipAt or 0) >= 60 then
                    Recruitment._secretSkipAt = now
                    Recruitment:_Skip("?", "secret")
                end
            end
            return
        end
        -- Somebody's /g naming who just joined: their welcome, this client's popup closes.
        if event == "CHAT_MSG_GUILD" then
            if not GuildOS.Compat.IsSecret(author) then Recruitment:OnGuildLine(msg, author) end
            return
        end
        if event ~= "CHAT_MSG_SYSTEM" then return end
        if not IsInGuild() then return end

        -- Detect "%s has joined the guild." ("%s" or a numbered "%1$s", #160)
        local args = GuildOS:MatchFormat(msg, ERR_GUILD_JOIN_S)
        local newMember = args and args[1]

        -- Fallback patterns for PT/EN clients
        if not newMember then
            newMember = msg:match("(.+) entrou na guilda%.")
                     or msg:match("(.+) has joined the guild%.")
        end

        if not newMember then return end

        -- Don't act on our own join.
        local myName = GuildOS.Compat.PlayerName()
        if newMember == myName then return end
        -- The first seconds after login: the roster is not read yet (said, not silent).
        if not Recruitment._rosterReady then Recruitment:_Skip(newMember, "notReady") return end

        -- Credit a recruitment join to whoever invited this player. This runs
        -- regardless of the welcome feature (engagement tracking is independent);
        -- RecordJoin only credits when THIS client has a matching pending invite.
        if GuildOS.RecruitEngagement then GuildOS.RecruitEngagement:RecordJoin(newMember) end

        -- The welcome message itself is opt-in and gated separately. The switch is the guild's, so it is on for
        -- members too: only an officer's client takes part in the election, the same officers WelcomePlace counts
        -- (Daniel: members and several officers sent it at once, a member sorting before the officers had place 0).
        if not GuildOS.db.recruitment.welcomeEnabled then Recruitment:_Skip(newMember, "off") return end
        if not GuildOS:IsOfficer() then
            local _, _, rankIndex = GetGuildInfo("player")
            local maxRank = (GuildOS.db.settings and GuildOS.db.settings.officerMaxRank) or 1
            Recruitment:_Skip(newMember, "rank", string.format("%s > %d", tostring(rankIndex or "?"), maxRank))
            return
        end

        Recruitment._knownMembers[newMember] = true
        Recruitment:OnJoinWelcome(newMember)
    end)
end

-- The game's line said `newMember` joined, on an officer's client with the welcome on: the election (above) decides
-- whether this client sends it, after its place's delay, unless a claim came first.
function Recruitment:OnJoinWelcome(newMember)
    -- Officers only: a member's client is never in the election, whatever its name.
    if not GuildOS:IsOfficer() then return false end
    -- Where the welcome waits for a click (WoW: Forever) and this character turned the "join" popups off (#539): it
    -- stays out of the election, no intent and no claim, so the other officers' clients send it as if it were
    -- offline. Where it goes out on its own there is no popup, and nothing changes.
    if GuildOS.Compat.NeedsClick() and not GuildOS:PopupOn("join") then self:_Skip(newMember, "popupsOff") return false end
    local myName = GuildOS.Compat.PlayerName()
    self._welcomedRecently = self._welcomedRecently or {}
    self._welcomeIntents = self._welcomeIntents or {}
    -- Dedup: already handled on this client, or welcomed within WELCOME_ONCE (a claim heard, a /reload since).
    if self._welcomedRecently[newMember] or self:RecentlyWelcomed(newMember) then
        local key = Recruitment.StableName(newMember)
        self:_Skip(newMember, "recent", self._claimBy and self._claimBy[key])
        return false
    end
    self._welcomedRecently[newMember] = true
    self:WatchJoin(newMember)
    C_Timer.After(90, function()
        Recruitment._welcomedRecently[newMember] = nil
        Recruitment._welcomeIntents[newMember]  = nil
    end)
    self._welcomeIntents[newMember] = self._welcomeIntents[newMember] or {}
    self._welcomeIntents[newMember][myName] = true
    -- For an officer on a client before #449: its tie-break reads the intents.
    if GuildOS.CommSystem then
        GuildOS.CommSystem:SendMessage(GuildOS.CommSystem.MSG_TYPES.WELCOME_INTENT, newMember, nil, "ALERT")
    end
    local delay
    local place = self:WelcomePlace()
    self._welcomeDone = self._welcomeDone or {}
    self._welcomeDone[Recruitment.StableName(newMember)] = nil
    if GuildOS.Compat.NeedsClick() then
        -- The popup comes after a short, scattered wait (2 to 8 s, the first in the election soonest): the first
        -- officer's claim, or the welcome itself in /g, usually lands before the others would see one. Away from the
        -- keyboard: last, so an officer who is there claims it first.
        delay = Recruitment.SelfAway() and Recruitment.AWAY_DELAY or Recruitment.ClickDelay(place)
    else
        delay = self.WELCOME_FIRST + self:WelcomePlace() * self.WELCOME_STEP
    end
    self._lastWelcomeDelay = delay   -- the tests read it
    if GuildOS.Compat.NeedsClick() then
        -- WoW: Forever: every officer in the election gets the popup (Scoob: "only works sometimes" — the first
        -- officer's claim, sent before its popup even showed, stood the others down, and nobody saw one when that
        -- officer was busy). What closes the others is the welcome itself: WELCOME_SENT, or a /g line that welcomes
        -- the member. The claim still goes out, when this client's popup actually shows (ShowWelcomePopup), for the
        -- officers on an older Guild OS, whose clients stand down for it as before.
        C_Timer.After(delay, function()
            local key = Recruitment.StableName(newMember)
            if Recruitment._welcomeDone and Recruitment._welcomeDone[key] then
                Recruitment:_Skip(newMember, "welcomed", Recruitment._welcomedBy and Recruitment._welcomedBy[key])
                return
            end
            if not GuildOS:PopupOn("join") then Recruitment:_Skip(newMember, "popupsOff") return end
            local back = Recruitment:BackInfo(newMember)
            local welcomeMsg = Recruitment:WelcomeMessage(back)
            if not welcomeMsg or welcomeMsg == "" then Recruitment:_Skip(newMember, "noMessage") return end
            Recruitment:MarkWelcomed(newMember)
            Recruitment:QueueWelcome(newMember)
        end)
        return true
    end
    C_Timer.After(delay, function()
        -- Another officer's claim came first (it marks the member welcomed here too): it sends it; this one says so.
        if Recruitment._welcomedRecently[newMember .. "_sent"] or Recruitment:RecentlyWelcomed(newMember) then
            local key = Recruitment.StableName(newMember)
            local by = Recruitment._claimBy and Recruitment._claimBy[key]
            Recruitment:_Skip(newMember, "claimed", by)
            Recruitment:_SayStoodDown(newMember, by)
            return
        end
        Recruitment._welcomedRecently[newMember .. "_sent"] = true
        Recruitment:MarkWelcomed(newMember)
        if GuildOS.CommSystem then
            GuildOS.CommSystem:SendMessage(GuildOS.CommSystem.MSG_TYPES.WELCOME_CLAIM, newMember, nil, "ALERT")
        end
        -- A member who returns gets the officers' welcome back, when they wrote one (#449).
        local back = Recruitment:BackInfo(newMember)
        local welcomeMsg = Recruitment:WelcomeMessage(back)
        if welcomeMsg and welcomeMsg ~= "" then
            Recruitment:SendWelcomeText(welcomeMsg, newMember, back)
        else
            Recruitment:_Skip(newMember, "noMessage")
        end
    end)
    return true
end

-- One line, once per member: "<joiner> joined: <officer> has the welcome." (another officer's client has it).
function Recruitment:_SayStoodDown(member, by)
    local key = Recruitment.StableName(member)
    if key == "" then return end
    self._saidStoodDown = self._saidStoodDown or {}
    if self._saidStoodDown[key] then return end
    self._saidStoodDown[key] = true
    if GuildOS.Print then
        GuildOS:Print(string.format(L["%s joined: %s has the welcome."], member, by or "?"))
    end
end

-- Another officer claimed `newMember`'s welcome (their popup opened), and this client stood down: when nothing of the
-- welcome shows in /g within WELCOME_FALLBACK seconds (that officer away, or the popup ignored), this officer's popup
-- comes, CLICK_STEP seconds after the one before it in the election. Where the welcome needs no click it went out
-- with the claim: nothing to cover. A newer claim (another officer covering first) or the welcome itself stops it.
function Recruitment:_WelcomeFallback(newMember, place)
    if not GuildOS.Compat.NeedsClick() then return false end
    local key = Recruitment.StableName(newMember)
    if key == "" or (self._welcomeDone and self._welcomeDone[key]) then return false end
    local heard = self._claimsHeard and self._claimsHeard[key] or 0
    C_Timer.After(Recruitment.WELCOME_FALLBACK + math.max(0, tonumber(place) or 0) * Recruitment.CLICK_STEP, function()
        if Recruitment._welcomeDone and Recruitment._welcomeDone[key] then return end
        local claims = Recruitment._claimsHeard and Recruitment._claimsHeard[key] or 0
        if claims > heard then return end   -- someone else covered first: their popup is up
        if not GuildOS:IsOfficer() or not GuildOS:PopupOn("join") then return end
        Recruitment:MarkWelcomed(newMember)
        if GuildOS.CommSystem then
            GuildOS.CommSystem:SendMessage(GuildOS.CommSystem.MSG_TYPES.WELCOME_CLAIM, newMember, nil, "ALERT")
        end
        Recruitment:QueueWelcome(newMember)
    end)
    return true
end
