if GuildOS.__yield then return end   -- GuildOS Lite with the full addon loaded (issue #480)

----------------------------------------------------------------------
-- Self-Found (issue #788, specs/self-found): a character of WoW: Forever's Hardcore realms that may not use the
-- auction house, trade, mail another player or open the guild bank. Who is one, and why something is refused.
-- Where the game has no Self-Found everything here answers no, and nothing is stored, sent or drawn.
----------------------------------------------------------------------
local L = GuildOS.L
local Compat = GuildOS.Compat

local SelfFound = {}
GuildOS.SelfFound = SelfFound

-- Whether this character is Self-Found now (it can be turned off for good at an Apprentice Watcher).
function SelfFound:Me() return Compat.IsSelfFound("player") == true end

-- Whether this realm has Self-Found characters.
function SelfFound:Allowed() return Compat.SelfFoundAllowed() or self:Me() end

-- What my own record says: true or false where the game has Self-Found, nil anywhere else.
function SelfFound:Mine()
    if not self:Allowed() then return nil end
    return self:Me()
end

-- The group's units by member key, read once a second at most: a list of crafters asks for each of them.
local units, unitsAt = {}, nil
local function unitOf(key)
    local t = GetTime()
    if not unitsAt or t - unitsAt >= 1 then
        units, unitsAt = {}, t
        for _, m in ipairs(Compat.GroupUnits()) do units[m.key] = m.unit end
    end
    return units[key]
end

-- Whether a player, by name or member key, is Self-Found: the client's word for me and my group, else what
-- their own addon said last. Unknown is no.
function SelfFound:Is(who)
    if type(who) ~= "string" or who == "" or not self:Allowed() then return false end
    local members = GuildOS.db and GuildOS.db.members or {}
    local key = members[who] and who or GuildOS:SenderKey(who)
    if key == GuildOS:GetPlayerKey(Compat.PlayerName(), GetRealmName()) then return self:Me() end
    local unit = unitOf(key)
    local live = unit and Compat.IsSelfFound(unit)
    if type(live) == "boolean" then return live end
    return type(members[key]) == "table" and members[key].selfFound == true
end

-- Why I may not do it myself, or nil.
function SelfFound:MyBar()
    if not self:Me() then return nil end
    return L["You are Self-Found: the game does not let you trade, mail, or use the auction house or the guild bank."]
end

-- Why nothing can change hands between me and `who`, or nil.
function SelfFound:Bar(who)
    local mine = self:MyBar()
    if mine then return mine end
    if who and self:Is(who) then
        return string.format(L["%s is Self-Found and cannot trade."], who:match("^([^-]+)") or who)
    end
end

-- The crafters who can hand over what they make, and how many cannot. `keyOf(c)` gives one's member key.
function SelfFound:Split(crafters, keyOf)
    if not self:Allowed() then return crafters or {}, 0 end
    local can, cannot = {}, 0
    for _, c in ipairs(crafters or {}) do
        if self:Is(keyOf(c)) then cannot = cannot + 1 else can[#can + 1] = c end
    end
    return can, cannot
end

-- A button for something a Self-Found character may not do: off with the reason, checked each time it shows.
function SelfFound:Gate(btn)
    local function paint()
        local why = SelfFound:MyBar()
        if why or btn.selfFoundBar then
            btn:SetEnabled(why == nil)
            GuildOS.UI:SetDisabledReason(btn, why)
        end
        btn.selfFoundBar = why
    end
    btn:HookScript("OnShow", paint)
    paint()
end
