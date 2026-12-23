----------------------------------------------------------------------
-- Guild OS - Recruiting reminder (issue #714, guildos-web#1667)
--
-- guildos.me tells an officer's companion that the guild is not on its recruiting list
-- (GOSGILD1.recruitNudge = { key }), and this shows it to the officer: a line in For you and a card on
-- the Recruiting sheet, with the address of the site's short screen, already filled in. The site is the
-- one place recruiting opens (specs/071 there), so nothing here opens or changes anything.
--
-- No field is "nothing to say", never "the guild is recruiting": an older site, no companion and a guild
-- already on the list all show nothing. Nothing is stored but when "Not now" runs out.
----------------------------------------------------------------------
local RecruitNudge = {}
GuildOS.RecruitNudge = RecruitNudge

RecruitNudge.HIDE_S = 14 * 86400   -- the site's "Not now" lasts the same (NUDGE_DAYS)

-- The guild's key on the site when it sent the reminder, else nil. One line the game shows: nothing that
-- could open a colour or a link (as the loot rule's key, CompanionImport:SiteGuildRule).
function RecruitNudge:Key()
    local I = GuildOS.CompanionImport
    local block = I and I.GuildBlock and I:GuildBlock()
    local n = block and block.recruitNudge
    local key = type(n) == "table" and n.key
    if type(key) ~= "string" or #key < 1 or #key > 96 or key:find("[|%c]") then return nil end
    -- Beside the guild's own ad the site would contradict itself: the ad wins.
    if block.recruitAd ~= nil then return nil end
    return key
end

-- For the GM and the officers, until they put it away.
function RecruitNudge:Due(now)
    if not GuildOS.db or not GuildOS:IsOfficer() then return false end
    if (now or GetServerTime()) < (tonumber(GuildOS.db.recruitNudgeHiddenUntil) or 0) then return false end
    return self:Key() ~= nil
end

function RecruitNudge:Hide(now)
    GuildOS.db.recruitNudgeHiddenUntil = (now or GetServerTime()) + self.HIDE_S
end

-- The short screen on the site, the key encoded as the site encodes it. `from` is what its funnel counts.
function RecruitNudge:Url()
    local key = self:Key()
    if not key then return nil end
    return string.format("https://guildos.me/guild/%s/recruiting?from=addon&utm_source=addon",
        (key:gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end)))
end
