----------------------------------------------------------------------
-- Guild OS - Profession sync (WoW: Forever, issue #31)
--
-- The "prof" SyncService domain. A member announces a summary: rank, max, specialization
-- and a hash of the recipe list, per profession. A guildmate whose stored hash differs asks
-- for that one list; the crafter answers once, by whisper, or on the guild channel when
-- several asked within a few seconds. Lists travel once per change, never on a timer.
--
--   sum   GUILD          { p = { [line] = { r, m, s, h, n } } }
--   ask   GUILD          {}                           everyone answers with its own sum
--   req   WHISPER        { l = { line, ... } }
--   list  WHISPER|GUILD  { l = line, h = hash, r = { ids }, x = { extra ids } }
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
if GuildOS.Client.isAnniversary then return end

local ProfSync = {}
GuildOS.ProfSync = ProfSync

local Compat = GuildOS.Compat
local DOMAIN = "prof"
ProfSync.SUMMARY_EVERY = 600   -- heartbeat summary
ProfSync.CHANGE_DELAY = 10     -- one summary for a burst of changes
ProfSync.AGGREGATE = 3         -- requests for a line gathered before answering
ProfSync.REASK_AFTER = 120     -- a list that never came is asked for again

function ProfSync:Initialize()
    self.asked = {}      -- [sender .. ":" .. line] = { h = hash, at = time }
    self.outgoing = {}   -- [line] = { [requester] = true }
    GuildOS.SyncService:On(DOMAIN, function(env, sender) ProfSync:OnEnvelope(env, sender) end)
    Compat.After(math.random(5, 15), function() ProfSync:Refresh() end)
    Compat.NewTicker(self.SUMMARY_EVERY, function() ProfSync:PublishSummary() end)
end

-- My summary out, and everyone's asked for: at login and on the window's Sync (audit B26).
function ProfSync:Refresh()
    self:PublishSummary()
    GuildOS.SyncService:Publish(DOMAIN, "ask", {})
end

function ProfSync:PublishSummary()
    GuildOS.SyncService:Publish(DOMAIN, "sum", { p = GuildOS.Professions:OwnSummary() })
end

-- Publish once things have been quiet for `delay` seconds (CHANGE_DELAY by default): a later
-- call pushes the summary back, so levelling a profession sends one summary, not one per craft.
function ProfSync:ScheduleSummary(delay)
    delay = delay or self.CHANGE_DELAY
    local due = GetServerTime() + delay
    if not self.summaryDue or due > self.summaryDue then self.summaryDue = due end
    if self.summaryPending then return end
    self.summaryPending = true
    local function fire()
        local wait = (self.summaryDue or 0) - GetServerTime()
        if wait > 0 then
            Compat.After(wait, fire)
            return
        end
        self.summaryPending, self.summaryDue = false, nil
        self:PublishSummary()
    end
    Compat.After(delay, fire)
end

-- The member key of a guildmate sender, or nil when the sender is not in the guild roster.
-- The key comes from who sent the message, never from what it says. On WoW: Forever a sender is "First-Surname": a
-- cut at the hyphen looked up the first name alone, refused the member or filed them under a namesake (2.9.6, #482).
-- Only whether the sender is on the roster is asked (issue #501): GetMemberRecord answered the same, after building
-- the member's whole record, gear decoded, for every message.
function ProfSync:SenderKey(sender)
    if type(sender) ~= "string" then return nil end
    local short = GuildOS:ShortName(sender)
    if not short or short == "" then return nil end
    if not Compat.FindGuildRosterIndex(short, GuildOS:SenderRealm(sender) or GetRealmName()) then return nil end
    return GuildOS:SenderKey(sender)
end

function ProfSync:OnEnvelope(env, sender)
    local key = self:SenderKey(sender)
    local data = env and env.data
    if not key or type(data) ~= "table" then return end
    if env.act == "sum" then
        self:OnSummary(key, sender, data.p)
    elseif env.act == "ask" then
        -- On its own short timer: a member busy levelling (the change debounce keeps moving) still
        -- answers a guildmate who just logged in.
        if not self.askPending then
            self.askPending = true
            Compat.After(math.random(1, 8), function()
                self.askPending = false
                self:PublishSummary()
            end)
        end
    elseif env.act == "req" then
        self:OnRequest(sender, data.l)
    elseif env.act == "list" then
        GuildOS.Professions:ApplyList(key, data.l, data.h, data.r, data.x)
    end
end

function ProfSync:OnSummary(key, sender, p)
    local need = GuildOS.Professions:ApplySummary(key, p)
    if not need or #need == 0 then return end
    local rec = GuildOS.Professions:Get(key)
    local now = GetServerTime()
    local ask = {}
    for _, line in ipairs(need) do
        local tag = sender .. ":" .. line
        local h = rec.profs[line].h
        local a = self.asked[tag]
        if not a or a.h ~= h or now - a.at > self.REASK_AFTER then
            self.asked[tag] = { h = h, at = now }
            ask[#ask + 1] = line
        end
    end
    if #ask == 0 then return end
    Compat.After(math.random(2, 6), function()
        -- A guild-wide answer to someone else may have brought the list meanwhile.
        local still, current = {}, GuildOS.Professions:Get(key)
        for _, line in ipairs(ask) do
            local e = current and current.profs[line]
            if e and not e.recipes and e.h == self.asked[sender .. ":" .. line].h then still[#still + 1] = line end
        end
        if #still > 0 then GuildOS.SyncService:Publish(DOMAIN, "req", { l = still }, { target = sender }) end
    end)
end

function ProfSync:OnRequest(sender, lines)
    if type(lines) ~= "table" or #lines > GuildOS.Professions.MAX_LINES then return end
    for _, line in ipairs(lines) do
        if type(line) == "number" and GuildOS.Professions:OwnLine(line) then
            local waiting = self.outgoing[line]
            if not waiting then
                waiting = {}
                self.outgoing[line] = waiting
                Compat.After(self.AGGREGATE, function() self:FlushLine(line) end)
            end
            waiting[sender] = true
        end
    end
end

-- Answer everyone who asked for a line: a whisper for one, the guild channel for several.
function ProfSync:FlushLine(line)
    local waiting = self.outgoing[line]
    self.outgoing[line] = nil
    local e = GuildOS.Professions:OwnLine(line)
    if not (waiting and e and e.recipes) then return end
    local only, count = nil, 0
    for name in pairs(waiting) do
        only, count = name, count + 1
    end
    GuildOS.SyncService:Publish(DOMAIN, "list", { l = line, h = e.h, r = e.recipes, x = e.extra or {} },
        { target = count == 1 and only or nil })
end
