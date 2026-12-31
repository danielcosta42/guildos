----------------------------------------------------------------------
-- Guild OS - A core's "Invite all" (Raids › Cores, the Roster tab)
--
-- One button on a core's roster that builds the night's raid from the core: its members (starters first, by role,
-- then reserves) and the night's guests. Each click does the next step, decided from the group as it is at that
-- moment, the way the site's Start raid button does (CompanionImport's RaidStart, issue #400):
--   invite   as many as the group has room for: alone the first four, a party its free seats, a raid all the rest
--   convert  a party the night outgrows becomes a raid (C_PartyInfo.ConvertToRaid), from the click
--   arrange  once in a raid, everyone into the group the raid leader set (the Groups part of Raid Tools, else the
--            site's planned groups); nobody is moved without one, so the join order stays
-- WoW: Forever's C_PartyInfo.InviteUnit carries no hardware-event restriction (its API documentation, branch
-- `forever` of the game's UI source: no HasRestrictions, no #hwevent), and the Start raid button has sent a party's
-- worth of invites from one click there since 2.x. Invites only ever go from a click (or the key press bound to the
-- same button while there is something to do): from a timer or an event the game drops them on Forever
-- (Compat.NeedsClick). Should the game take only the first of a click's invites (no answer at all for the others a
-- few seconds on), the button falls back to one invite a click for the session and says so.
--
-- Never me, nobody already in the group, nobody the guild roster shows offline, nobody asked less than a minute
-- ago; who declined or is in another group (the game's system line) is shown and left alone for five minutes.
-- Nobody is ever removed. Session only; frame-free but for its event frame. UI: UI/CorePanel.lua.
----------------------------------------------------------------------
local CI = {}
GuildOS.CoreInvite = CI
local L = GuildOS.L

local PARTY_MAX = 5
local FIRST_WAVE = PARTY_MAX - 1    -- invited before there is a group: a party besides me
local RAID_MAX = 40
local INVITE_WAIT = 60              -- seconds an invite is left to its answer (the game's popup lasts a minute)
local ANSWER_HOLD = 300             -- seconds a "declined" or "in another group" keeps somebody out of the clicks
local SESSION_HOLD = 3 * 3600       -- seconds the groups keep being put right as people join, after the last click
local CONFIRM_AFTER = 4             -- seconds after a click's invites to see whether the game took them all
local ROLE_ORDER = { tank = 1, healer = 2, mdps = 3, rdps = 4 }

CI._asked = {}      -- [key] = GetTime() of the invite
CI._answer = {}     -- [key] = { what = "declined" | "elsewhere" | "notfound" | "sent", at = GetTime() }
CI._session = nil   -- { core = name, at = GetTime() of the last click }
CI._perClick = nil  -- nil: every invite the group has room for; 1 once the game took only one of a click's
CI._last = nil      -- what the last click did, for the card: { core, line }

local function Compat() return GuildOS.Compat end

local function firstName(s)
    return type(s) == "string" and (s:match("^([^%s%-]+)") or s) or nil
end

----------------------------------------------------------------------
-- Who: the core's night, in invite order
----------------------------------------------------------------------

--- The core's people for the night: { key, name, class, role, guest, bench }, starters by role then name, then the
--- guests, then the reserves. Pure but for CoreManager.
function CI:People(coreName)
    local CM = GuildOS.CoreManager
    local out = {}
    if not (CM and coreName) then return out end
    local seen = {}
    for key, rec in pairs(CM:GetMembers(coreName) or {}) do
        if type(rec) == "table" and type(key) == "string" then
            seen[key] = true
            out[#out + 1] = { key = key, name = rec.name or key, class = rec.class, role = rec.role,
                              bench = rec.status == "bench" }
        end
    end
    for key, rec in pairs(CM:GetGuests(coreName) or {}) do
        if type(rec) == "table" and type(key) == "string" and not seen[key] then
            out[#out + 1] = { key = key, name = rec.name or key, class = rec.class, role = rec.role, guest = true }
        end
    end
    local function tier(p) return p.bench and 3 or (p.guest and 2 or 1) end
    table.sort(out, function(a, b)
        local ta, tb = tier(a), tier(b)
        if ta ~= tb then return ta < tb end
        local ra, rb = ROLE_ORDER[a.role] or 9, ROLE_ORDER[b.role] or 9
        if ra ~= rb then return ra < rb end
        return tostring(a.name) < tostring(b.name)
    end)
    return out
end

-- The guild roster by key: { full = the roster's name, online = true | false | nil (secret or unknown) }.
local function guildByKey()
    local out = {}
    for i = 1, (GetNumGuildMembers and GetNumGuildMembers() or 0) do
        local full, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
        if type(full) == "string" and not Compat().IsSecret(full) then
            local key = GuildOS:KeyOfRosterName(full)
            if key then
                local on
                if not Compat().IsSecret(online) then on = online and true or false end
                out[key] = { full = full, online = on }
            end
        end
    end
    return out
end

-- The group as the client lists it (RaidTools' reading): { [key] = { group, index } }, "~First" too with surnames.
local function groupIndex()
    local RT = GuildOS.RaidTools
    return (RT and RT._GroupIndex and RT._GroupIndex()) or {}
end

local function inGroupOf(index, key, name)
    local e = index[key]
    if e then return e end
    -- A line read without the surname stands for its first name; one read whole that did not match is somebody
    -- else who shares the first name.
    if GuildOS.Client.has and GuildOS.Client.has.surnames then
        e = index["~" .. (firstName(name) or "")] or index["~" .. (firstName(key) or "")]
        if e and not (type(e.name) == "string" and e.name:find("[%s%-]")) then return e end
    end
    return nil
end

--- The name the invite takes: the guild roster's, which every client's invite reads (on WoW: Forever the whole
--- "First Surname"), else the core's record.
function CI.InviteName(p, guild)
    local g = guild and guild[p.key]
    local name = (g and g.full) or p.name or p.key
    if GuildOS.Client.isRetail then
        local I = GuildOS.CompanionImport
        if I and I.PlainName then return I.PlainName(name) end
    end
    return name
end

--- The night against the group: each person with `state` ("me", "here", "offline", "declined", "elsewhere",
--- "notfound", "waiting", "invite", or "fallen": dead on a Hardcore realm, #786), and the lists by state; n (how many we are), inRaid. `now` is the tests' clock.
function CI:Survey(coreName, now)
    now = now or GetTime()
    local C = Compat()
    local people = self:People(coreName)
    local guild, index = guildByKey(), groupIndex()
    local me = C.PlayerName()
    me = (type(me) == "string" and not C.IsSecret(me)) and GuildOS:GetPlayerKey(me) or nil
    local s = { people = people, n = GetNumGroupMembers() or 0, inRaid = (IsInRaid and IsInRaid()) and true or false,
                here = {}, fallen = {}, offline = {}, declined = {}, elsewhere = {}, notfound = {}, waiting = {}, invite = {},
                guild = guild }
    for _, p in ipairs(people) do
        local g = inGroupOf(index, p.key, p.name)
        local asked, ans = self._asked[p.key], self._answer[p.key]
        if asked and now - asked >= INVITE_WAIT then self._asked[p.key], asked = nil, nil end
        if ans and ans.what ~= "sent" and now - ans.at >= ANSWER_HOLD then self._answer[p.key], ans = nil, nil end
        local gr = guild[p.key]
        if p.key == me then
            p.state = "me"
        elseif g then
            p.state, p.group, p.index = "here", g.group, g.index
            self._asked[p.key], self._answer[p.key] = nil, nil
        elseif GuildOS.Fallen and GuildOS.Fallen:IsFallen(p.key) then
            p.state = "fallen"
        elseif gr and gr.online == false then
            p.state = "offline"
        elseif ans and (ans.what == "declined" or ans.what == "elsewhere" or ans.what == "notfound") then
            p.state = ans.what
        elseif asked then
            p.state = "waiting"
        else
            p.state = "invite"
        end
        local list = s[p.state]
        if list then list[#list + 1] = p end
    end
    return s
end

-- The seats an invite may fill now: in a raid all up to forty; alone the first wave; in a party its free seats.
-- Who is waiting on an answer holds a seat already.
local function room(s)
    if s.inRaid then return math.max(0, RAID_MAX - s.n - #s.waiting) end
    local free = (s.n <= 1) and FIRST_WAVE or (PARTY_MAX - s.n)
    return math.max(0, free - #s.waiting)
end
CI._Room = room

----------------------------------------------------------------------
-- Groups: where the raid leader wants each one
----------------------------------------------------------------------

--- The groups to put people in, { [key] = group }, and where they come from ("tools": the Groups part of Raid
--- Tools; "site": the site's planned groups), or nil with none: then nobody is moved and the join order stays.
function CI:WantedGroups()
    local RT = GuildOS.RaidTools
    if not RT then return nil end
    local want = RT.ConfiguredGroups and RT:ConfiguredGroups()
    if type(want) == "table" and next(want) then return want, "tools" end
    want = RT.SitePlannedGroups and RT:SitePlannedGroups()
    if type(want) == "table" and next(want) then return want, "site" end
    return nil
end

--- The raid's lines against `want`: { index, group, key } a line, keyed as `want` keys them where the line's own key
--- is not there but its first name stands for exactly one of them (a raid line on WoW: Forever may lack the
--- surname). Pure but for the group index given.
function CI.Lines(index, want)
    local byFirst = {}
    if GuildOS.Client.has and GuildOS.Client.has.surnames then
        for key in pairs(want) do
            local f = firstName(key)
            if f then byFirst[f] = (byFirst[f] == nil) and key or false end
        end
    end
    local lines = {}
    for key, e in pairs(index) do
        if key:sub(1, 1) ~= "~" and e.index and e.group and e.group >= 1 then
            local k = key
            if want[k] == nil and not (e.name or key):find("[%s%-]") then
                local alt = byFirst[firstName(key)]
                if alt then k = alt end
            end
            lines[#lines + 1] = { index = e.index, group = e.group, key = k }
        end
    end
    table.sort(lines, function(a, b) return a.index < b.index end)
    return lines
end

--- The moves that would put the raid where `want` says (RaidTools.PlanMoves), without making them.
function CI:PlannedMoves(want)
    local RT = GuildOS.RaidTools
    if not (want and RT and RT.PlanMoves) then return {} end
    return RT.PlanMoves(CI.Lines(groupIndex(), want), want, Compat().CanSwapRaidSubgroup())
end

--- Puts the raid into the wanted groups now: in a raid, as its leader or an assistant, out of combat. Never removes
--- anybody, and moves nobody without a wanted group. Returns (moves made, err).
function CI:Arrange()
    local C = Compat()
    if not (IsInRaid and IsInRaid()) then return 0, L["You need to be in a raid to organise groups."] end
    if not C.IsLeaderOrAssist() then return 0, L["Only the raid leader or an assistant can organise groups."] end
    if C.InCombat() then return 0, L["Not during combat."] end
    local want = self:WantedGroups()
    if not want then return 0, nil end
    local done = 0
    for _, m in ipairs(self:PlannedMoves(want)) do
        local ok
        if m.swap then ok = C.SwapRaidSubgroup(m.index, m.swap) else ok = C.SetRaidSubgroup(m.index, m.group) end
        if ok then done = done + 1 end
    end
    return done, nil
end

----------------------------------------------------------------------
-- The step: what the next click does
----------------------------------------------------------------------

--- The next step for the core: { kind, count, reason, survey }. kind: "invite" (count = who this click invites),
--- "convert" (a party the night outgrows), "arrange" (nobody left to invite, count = moves to make), "wait" (all
--- asked, answers awaited), "done", or "blocked" with the reason.
function CI:Next(coreName, now)
    local C = Compat()
    local s = self:Survey(coreName, now)
    local step
    if #s.people == 0 then
        step = { kind = "blocked", reason = L["This core has nobody to invite."] }
    elseif C.InCombat() then
        step = { kind = "blocked", reason = L["Not during combat."] }
    elseif not C.CanInvite() then
        step = { kind = "blocked", reason = L["Only the group's leader or an assistant can invite."] }
    else
        local left, r = #s.invite, room(s)
        if left > 0 and s.inRaid and r > 0 then
            step = { kind = "invite", count = math.min(left, r) }
        elseif left > 0 and not s.inRaid and s.n > 1 and s.n + left + #s.waiting > PARTY_MAX then
            step = { kind = "convert", count = left }
        elseif left > 0 and r > 0 then
            step = { kind = "invite", count = math.min(left, r) }
        else
            local moves = s.inRaid and #self:PlannedMoves(self:WantedGroups()) or 0
            if moves > 0 and C.IsLeaderOrAssist() then
                step = { kind = "arrange", count = moves }
            elseif #s.waiting > 0 or left > 0 then
                step = { kind = "wait", count = #s.waiting }
            else
                step = { kind = "done", count = 0 }
            end
        end
        if step.kind == "invite" and self._perClick then step.count = math.min(step.count, self._perClick) end
    end
    step.survey = s
    return step
end

--- What the button says for a step.
function CI.Label(step)
    local kind, n = step and step.kind, (step and tonumber(step.count)) or 0
    if kind == "invite" then return string.format(L["Invite all (%d now)"], n) end
    if kind == "convert" then return L["Convert to raid"] end
    if kind == "arrange" then return string.format(L["Arrange groups (%d out of place)"], n) end
    if kind == "wait" then return L["Invite all (waiting for answers)"] end
    if kind == "done" then return L["Raid ready"] end
    return L["Invite all"]
end

-- After a click's invites: when the game answered only the first of them (a "you have invited" line, a refusal,
-- or the person joining) and none of the others, it took one invite a click here; the others are asked again.
function CI:_CheckBatch(batch)
    if not batch or #batch.keys < 2 then return end
    local answered, first = 0, false
    local index = groupIndex()
    for i, key in ipairs(batch.keys) do
        local a = self._answer[key]
        if (a and a.at >= batch.at) or not self._asked[key] or inGroupOf(index, key, key) then
            answered = answered + 1
            if i == 1 then first = true end
        end
    end
    if answered == 1 and first then
        self._perClick = 1
        for i = 2, #batch.keys do self._asked[batch.keys[i]] = nil end
        GuildOS:Print(L["The game took one invite of that click: Invite all now sends one invite a click."])
        if self.onChange then pcall(self.onChange) end
    end
end

--- The click: does what Next says. In a raid it also puts whoever is in already into their groups. Returns
--- { kind, count, reason, survey, total }.
function CI:Run(coreName, now)
    now = now or GetTime()
    local step = self:Next(coreName, now)
    local s = step.survey
    local out = { kind = step.kind, count = 0, reason = step.reason, survey = s }
    if step.kind ~= "blocked" then self._session = { core = coreName, at = now } end
    if step.kind == "invite" then
        local C = Compat()
        local batch = { at = now, keys = {} }
        for i = 1, step.count do
            local p = s.invite[i]
            C.InviteUnit(CI.InviteName(p, s.guild))
            self._asked[p.key] = now
            if self._answer[p.key] and self._answer[p.key].what == "sent" then self._answer[p.key] = nil end
            batch.keys[#batch.keys + 1] = p.key
            out.count = out.count + 1
        end
        if #batch.keys > 1 and not self._perClick then
            C.After(CONFIRM_AFTER, function() CI:_CheckBatch(batch) end)
        end
        if s.inRaid then out.moved = self:Arrange() end
    elseif step.kind == "convert" then
        out.converted = Compat().ConvertToRaid()
    elseif step.kind == "arrange" then
        out.moved, out.reason = self:Arrange()
        out.count = out.moved or 0
    end
    return out
end

--- How far the night is: invited or in the group, against everyone the night can have (all but the offline).
function CI.Progress(s)
    local total = #s.people - #s.offline - #s.fallen
    for _, p in ipairs(s.people) do if p.state == "me" then total = total - 1 end end
    return #s.here + #s.waiting, math.max(0, total)
end

--- The line a click's result says.
function CI.Say(result)
    if result.reason then return result.reason end
    local kind = result.kind
    if kind == "invite" then
        local s = CI:Survey(CI._session and CI._session.core)
        local done, total = CI.Progress(s)
        local more = #s.invite > 0
        return string.format(more and L["Invited %d (%d of %d in or asked). Click again for the rest."]
            or L["Invited %d (%d of %d in or asked)."], result.count or 0, done, total)
    elseif kind == "convert" then
        return result.converted and L["The group is a raid now. Click again to invite the rest."]
            or L["The game did not turn the group into a raid."]
    elseif kind == "arrange" then
        return string.format(L["Moved %d into their groups."], result.count or 0)
    elseif kind == "wait" then
        return L["Waiting for the invited to answer."]
    end
    return L["Raid ready"]
end

--- One click of the button (or a press of its key): Run, remembered for the card and said in chat.
function CI:Click(coreName)
    local result = self:Run(coreName)
    local line = CI.Say(result)
    self._last = { core = coreName, line = line }
    if line then GuildOS:Print(line) end
    if self.onChange then pcall(self.onChange) end
    return result
end

--- What the card shows, for `coreName`: the last click's line (this core's only).
function CI:LastLine(coreName)
    return self._last and self._last.core == coreName and self._last.line or nil
end

--- What the card shows of the night, as one string: the core's card is built again only when it changed.
function CI:Sig(coreName)
    local s = self:Survey(coreName)
    local out = { tostring(s.n), tostring(s.inRaid), tostring(self._perClick), tostring(self:LastLine(coreName)) }
    for _, p in ipairs(s.people) do out[#out + 1] = p.key .. "=" .. tostring(p.state) .. tostring(p.group) end
    return table.concat(out, "\2")
end

--- Whether an invite night is going on for a core (a click in the last hours): the groups are put right as people
--- join, and the key is bound while there is more to do.
function CI:Active(now)
    local ses = self._session
    return ses ~= nil and (now or GetTime()) - ses.at < SESSION_HOLD, ses and ses.core
end

----------------------------------------------------------------------
-- The game's answers: "you have invited", "declines", "is already in a group", "cannot find player"
----------------------------------------------------------------------

-- The session's person a system line's name stands for: by key, then the whole name, then the one first name.
local function personNamed(name)
    local active, core = CI:Active()
    if not active or type(name) ~= "string" or name == "" then return nil end
    local people = CI:People(core)
    local key = GuildOS:SenderKey(name)
    local byFirst, f = nil, firstName(GuildOS:SenderName(name) or name)
    for _, p in ipairs(people) do
        if p.key == key or p.name == name then return p.key end
        if f and firstName(p.name) == f then byFirst = (byFirst == nil) and p.key or false end
    end
    return byFirst or nil
end

local ANSWERS = {
    { global = "ERR_INVITE_PLAYER_S", what = "sent" },
    { global = "ERR_DECLINE_GROUP_S", what = "declined" },
    { global = "ERR_ALREADY_IN_GROUP_S", what = "elsewhere" },
    { global = "ERR_BAD_PLAYER_NAME_S", what = "notfound" },
}

--- A system line: when it answers an invite of the night, kept. Returns the state it set, or nil.
function CI:OnSystem(msg, now)
    if type(msg) ~= "string" or Compat().IsSecret(msg) or not self:Active(now) then return nil end
    for _, a in ipairs(ANSWERS) do
        local fmt = _G[a.global]
        local args = type(fmt) == "string" and GuildOS:MatchFormat(msg, fmt)
        if args and args[1] then
            local key = personNamed(args[1])
            if key then
                self._answer[key] = { what = a.what, at = now or GetTime() }
                if a.what ~= "sent" then self._asked[key] = nil end
                if self.onChange then pcall(self.onChange) end
                return a.what
            end
            return nil
        end
    end
    return nil
end

-- As people join: their groups put right (from the roster event, out of combat, in a raid I lead or assist; the
-- group moves carry no hardware-event restriction), at most once a second, and the card read again.
local arrangeQueued = false
function CI:OnRoster()
    if not self:Active() then return end
    if self.onChange then pcall(self.onChange) end
    if arrangeQueued then return end
    arrangeQueued = true
    Compat().After(1, function()
        arrangeQueued = false
        if CI:Active() and IsInRaid and IsInRaid() and not Compat().InCombat() and Compat().IsLeaderOrAssist() then
            CI:Arrange()
        end
    end)
end

function CI:Initialize()
    if self._started then return end
    self._started = true
    local f = CreateFrame("Frame")
    Compat().RegisterEvent(f, "CHAT_MSG_SYSTEM")
    Compat().RegisterEvent(f, "GROUP_ROSTER_UPDATE")
    f:SetScript("OnEvent", function(_, event, msg)
        if event == "CHAT_MSG_SYSTEM" then
            GuildOS:SafeCall(CI.OnSystem, CI, msg)
        else
            GuildOS:SafeCall(CI.OnRoster, CI)
        end
    end)
end
