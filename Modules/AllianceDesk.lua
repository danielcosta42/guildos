----------------------------------------------------------------------
-- Guild OS - The alliance managed from the game (issue #617; guildos-web specs/156 §6, PR #1437)
--
-- The open alliance is free and is managed here, in Salão › Alliance: create, invite by code or by guild name,
-- accept, leave, remove, hand over the lead, the alliance's items and what this guild sends and receives. Nothing
-- goes between guilds in the game: each ask is a request the companion carries to guildos.me with the guild
-- master's own export (GOSCOMP1.allianceOps), and the site applies it with the same rules as its own screens and
-- answers it on the desk (GOSGILD1.allianceDesk) of an officer's code. Family mode stays configured on the site.
--
--   * WHO ASKS: the guild master, and an officer with the permission. The site takes the requests from the guild
--     master's own export (rank 0 on the upload's roster) carried by an officer's code, or from the code of an
--     officer who decides for the guild (the desk's `decides`); anybody else's are never sent (Desk:CanDecide).
--   * THE QUEUE (db.allianceOps, the guild's): each request { id, at, op, ... } waits until the desk answers its
--     id, or for STALE seconds (the site refuses one older than 7 days, never runs it late). The export carries the
--     oldest MAX_OPS at a time. A second change of the same switches (items, share) replaces one still waiting.
--   * THE DESK: the invites named for this guild, and the site's answers of the last 7 days (ok, or a refusal and
--     its reason; an open invite's code). An answer leaves the queue and stays readable here for a week.
--   * HONEST STATES: a request waits for the companion's next upload ("reaches the other guilds on the next send"),
--     then for the site's answer; a refusal is said with its reason until the guild master dismisses it. Without the
--     companion nothing leaves this computer, and the screen says so.
--
-- Business logic only: UI/AlliancePanel.lua reads and calls this.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local Desk = {}
GuildOS.AllianceDesk = Desk
local L = GuildOS.L

Desk.MAX_OPS   = 10           -- requests one upload carries (the site's OPS_MAX)
Desk.KEEP      = 30           -- requests waiting at most
Desk.STALE     = 7 * 86400    -- seconds a request waits before it is dropped (the site refuses it after that)
Desk.DONE_KEEP = 20           -- answers kept to show
Desk.NAME_MAX  = 48           -- characters of an alliance's name (the site's)
Desk.TAG_MAX   = 12
Desk.GUILD_MAX = 64
Desk.CODE_MAX  = 20
Desk.ID_MAX    = 40
Desk.OPS = { create = true, invite = true, accept = true, leave = true, remove = true, items = true, share = true,
             lead = true, takeLead = true, revoke = true, rotate = true, dissolve = true }
Desk.ITEMS = { "chat", "room", "raids", "directory", "crafters", "candidates", "bans", "map" }
-- What the leader starts an alliance with (the site's START_ITEMS).
Desk.START_ITEMS = { chat = true, room = true, raids = false, directory = false, crafters = false, candidates = false,
                     bans = false, map = false }

local function now() return (GetServerTime and GetServerTime()) or 0 end

-- One line the game can show and the site takes: trimmed, 1..max characters, no bar, no control character.
local function line(v, max)
    if type(v) ~= "string" then return nil end
    v = v:gsub("^%s+", ""):gsub("%s+$", "")
    if v == "" or v:find("[|%c]") or GuildOS:Utf8Len(v) > max then return nil end
    return v
end
Desk.Line = line

-- Pure. The items as the site takes them: every item a boolean.
function Desk.ReadItems(v)
    if type(v) ~= "table" then return nil end
    local out = {}
    for _, i in ipairs(Desk.ITEMS) do
        if type(v[i]) ~= "boolean" then return nil end
        out[i] = v[i]
    end
    return out
end

-- Pure. A share as the site takes it: every item { send, recv } of booleans.
function Desk.ReadShare(v)
    if type(v) ~= "table" then return nil end
    local out = {}
    for _, i in ipairs(Desk.ITEMS) do
        local side = v[i]
        if type(side) ~= "table" or type(side.send) ~= "boolean" or type(side.recv) ~= "boolean" then return nil end
        out[i] = { send = side.send, recv = side.recv }
    end
    return out
end

-- Pure. A request's own fields checked as the site checks them (alliance-ops.ts readOp): the request to keep, or nil
-- and why (a key of Desk.WHY).
function Desk.Build(op, f)
    f = type(f) == "table" and f or {}
    if not Desk.OPS[op] then return nil, "op" end
    local r = { op = op }
    if op == "create" then
        r.name, r.tag = line(f.name, Desk.NAME_MAX), GuildOS.Alliance.NormalizeTag(f.tag or "")
        if not r.name or GuildOS:Utf8Len(r.name) < 2 then return nil, "bad-name" end
        if r.tag == "" or #r.tag > Desk.TAG_MAX then return nil, "bad-tag" end
    elseif op == "invite" then
        if f.guild ~= nil and f.guild ~= "" then
            r.guild = line(f.guild, Desk.GUILD_MAX)
            if not r.guild then return nil, "unknown-guild" end
        end
    elseif op == "accept" then
        local code = f.code ~= nil and f.code ~= "" and line(f.code, Desk.CODE_MAX) or nil
        local invite = f.invite ~= nil and line(f.invite, Desk.ID_MAX) or nil
        if (code == nil) == (invite == nil) then return nil, "invite-gone" end
        r.code, r.invite = code, invite
    elseif op == "remove" or op == "lead" then
        r.guild = line(f.guild, Desk.GUILD_MAX)
        if not r.guild then return nil, "not-member" end
    elseif op == "items" then
        r.items = Desk.ReadItems(f.items)
        if not r.items then return nil, "op" end
    elseif op == "share" then
        r.share = Desk.ReadShare(f.share)
        if not r.share then return nil, "op" end
    elseif op == "revoke" then
        r.invite = line(f.invite, Desk.ID_MAX)
        if not r.invite then return nil, "invite-gone" end
    end
    return r
end

----------------------------------------------------------------------
-- The queue
----------------------------------------------------------------------
function Desk:Store()
    local db = GuildOS.db
    db.allianceOps = type(db.allianceOps) == "table" and db.allianceOps or {}
    local s = db.allianceOps
    s.list = type(s.list) == "table" and s.list or {}
    s.done = type(s.done) == "table" and s.done or {}
    s.dismissed = type(s.dismissed) == "table" and s.dismissed or {}
    s.declined = type(s.declined) == "table" and s.declined or {}
    return s
end

-- Who decides for the guild from the game (Desk.Decides): the guild master, and an officer whose companion code
-- belongs to someone who decides for the guild on the site (Daniel, 2026-12-15: GM and officers with the permission).
-- The site says so on the desk (`decides`, guildos-web codeOwnerDecides: GUILD_MANAGE, PERMISSIONS_MANAGE or Manage
-- Server on the guild's primary Discord server) and takes that officer's requests by the same rule.
function Desk.Decides()
    if GuildOS:IsGuildMaster() == true then return true end
    local desk = Desk:Current()
    return desk ~= nil and desk.decides == true and GuildOS:IsOfficer() == true
end

-- Whether this client may ask the site for a change, on the guild the character logged in with.
function Desk:CanDecide()
    if not GuildOS.db or not GuildOS:StillOnGuildDB() then return false end
    return Desk.Decides() and true or false
end

-- A request id the site takes ([A-Za-z0-9-]{1,32}), unique on this guild's queue.
function Desk:_NewId()
    local s = self:Store()
    s.seq = (tonumber(s.seq) or 0) + 1
    return string.format("g%x-%x-%d", now(), math.random(0, 0xffff), s.seq)
end

-- Asks for `op` with `fields`. (id) when it waits for the companion, or (nil, why).
function Desk:Ask(op, fields)
    if not self:CanDecide() then return nil, "not-yours" end
    local r, why = Desk.Build(op, fields)
    if not r then return nil, why end
    local s = self:Store()
    -- A second change of the same switches replaces the one still waiting: the newest is what the leader wants.
    if op == "items" or op == "share" then
        for i = #s.list, 1, -1 do
            if s.list[i].op == op then table.remove(s.list, i) end
        end
    end
    if #s.list >= Desk.KEEP then return nil, "full-queue" end
    r.id, r.at = self:_NewId(), now()
    s.list[#s.list + 1] = r
    self:_Notify()
    return r.id
end

-- Pure. A request as it goes on the wire: { id, at, op, ... } with only the contract's fields.
function Desk.Wire(r)
    local w = { id = r.id, at = r.at, op = r.op }
    for _, k in ipairs({ "name", "tag", "guild", "code", "invite", "items", "share" }) do
        if r[k] ~= nil then w[k] = r[k] end
    end
    return w
end

-- GOSCOMP1.allianceOps: the oldest MAX_OPS waiting, nil with none or when this export is not the guild master's
-- (the site would ignore them). Every export carries them again until the desk answers: the site runs each id once.
function Desk:ForExport()
    if not self:CanDecide() then return nil end
    self:Reconcile()
    local s = self:Store()
    if #s.list == 0 then return nil end
    local out = {}
    for i = 1, math.min(#s.list, Desk.MAX_OPS) do out[#out + 1] = Desk.Wire(s.list[i]) end
    return out
end

----------------------------------------------------------------------
-- The desk (GOSGILD1.allianceDesk, an officer's code only)
----------------------------------------------------------------------
-- Pure. The desk held to its shape (the inbox is untrusted): { invites, replies }, each entry out of shape passed
-- over alone. Nil when there is none.
function Desk.Read(v)
    if type(v) ~= "table" then return nil end
    local out = { invites = {}, replies = {}, sent = {}, decides = v.decides == true or nil }
    for i = 1, math.min(type(v.invites) == "table" and #v.invites or 0, 10) do
        local e = v.invites[i]
        if type(e) == "table" then
            local id, name, tag, from = line(e.id, Desk.ID_MAX), line(e.alliance, Desk.NAME_MAX),
                line(e.tag, Desk.TAG_MAX), line(e.from, Desk.GUILD_MAX)
            local exp = GuildOS.Finite and GuildOS.Finite(e.expiresAt)
            if id and name and tag and from and exp then
                out.invites[#out.invites + 1] = { id = id, alliance = name, tag = tag, from = from, expiresAt = exp }
            end
        end
    end
    -- The invites this guild's alliance has open (guildos-web specs/156 §6, #1445, additive): a named one with its
    -- guild, an open one marked `open` (the site keeps only its code's hash). Cancelled by its id (op revoke).
    for i = 1, math.min(type(v.sent) == "table" and #v.sent or 0, 10) do
        local e = v.sent[i]
        if type(e) == "table" then
            local id = line(e.id, Desk.ID_MAX)
            local guild = e.guild ~= nil and line(e.guild, Desk.GUILD_MAX) or nil
            local open = guild == nil and e.open == true or nil
            local exp = GuildOS.Finite and GuildOS.Finite(e.expiresAt)
            local made = e.createdAt ~= nil and GuildOS.Finite and GuildOS.Finite(e.createdAt) or nil
            if id and exp and (guild or open) then
                out.sent[#out.sent + 1] = { id = id, guild = guild, open = open, expiresAt = exp, createdAt = made }
            end
        end
    end
    for i = 1, math.min(type(v.replies) == "table" and #v.replies or 0, 20) do
        local e = v.replies[i]
        if type(e) == "table" then
            local id, op = line(e.id, 32), type(e.op) == "string" and Desk.OPS[e.op] and e.op or nil
            local at = GuildOS.Finite and GuildOS.Finite(e.at)
            if id and op and at and type(e.ok) == "boolean" then
                out.replies[#out.replies + 1] = {
                    id = id, op = op, ok = e.ok, at = at,
                    reason = e.reason ~= nil and line(e.reason, 32) or nil,
                    code = e.code ~= nil and line(e.code, Desk.CODE_MAX) or nil,
                    expiresAt = e.expiresAt ~= nil and GuildOS.Finite and GuildOS.Finite(e.expiresAt) or nil,
                    otherWorld = e.otherWorld == true or nil,
                }
            end
        end
    end
    return out
end

-- The desk this client's block holds, or nil (no block, a member's code, nothing on it).
function Desk:Current()
    local I = GuildOS.CompanionImport
    local block = I and I.GuildBlock and I:GuildBlock()
    if type(block) ~= "table" then return nil end
    if self._readOf ~= block.allianceDesk then
        self._readOf, self._read = block.allianceDesk, Desk.Read(block.allianceDesk)
    end
    return self._read
end

-- The desk's answers taken in: a request answered leaves the queue and its answer is kept (DONE_KEEP); a request
-- older than STALE is dropped. True when anything changed.
function Desk:Reconcile()
    if not GuildOS.db then return false end
    local s = self:Store()
    local desk = self:Current()
    local byId = {}
    for _, r in ipairs(desk and desk.replies or {}) do byId[r.id] = r end
    local changed = false
    local t = now()
    for i = #s.list, 1, -1 do
        local r = s.list[i]
        local answer = byId[r.id]
        if answer then
            table.remove(s.list, i)
            table.insert(s.done, 1, { id = r.id, op = r.op, ok = answer.ok, reason = answer.reason, code = answer.code,
                                      expiresAt = answer.expiresAt, at = answer.at, guild = r.guild, name = r.name,
                                      otherWorld = answer.otherWorld })
            changed = true
        elseif t - (tonumber(r.at) or 0) > Desk.STALE then
            table.remove(s.list, i)
            table.insert(s.done, 1, { id = r.id, op = r.op, ok = false, reason = "stale", at = t, guild = r.guild })
            changed = true
        end
    end
    for i = #s.done, Desk.DONE_KEEP + 1, -1 do s.done[i] = nil end
    if changed then self:_Notify() end
    return changed
end

-- What waits: { { id, op, label } }, oldest first.
function Desk:Pending()
    self:Reconcile()
    local out = {}
    for _, r in ipairs(self:Store().list) do
        out[#out + 1] = { id = r.id, op = r.op, label = Desk.Label(r) }
    end
    return out
end

-- The newest request of `op` still waiting, or nil.
function Desk:Waiting(op)
    local list = self:Store().list
    for i = #list, 1, -1 do
        if list[i].op == op then return list[i] end
    end
    return nil
end

-- The site's refusals of the last week that the guild master has not dismissed: { { id, op, label, why } }.
function Desk:Refusals()
    local s = self:Store()
    local out, t = {}, now()
    for _, d in ipairs(s.done) do
        if not d.ok and not s.dismissed[d.id] and t - (tonumber(d.at) or 0) <= Desk.STALE then
            out[#out + 1] = { id = d.id, op = d.op, label = Desk.Label(d), why = Desk.WhyText(d.reason) }
        end
    end
    return out
end

function Desk:Dismiss(id)
    if type(id) == "string" then
        self:Store().dismissed[id] = now()
        self:_Notify()
    end
end

-- The newest open invite's code the site gave back, still valid: (code, expiresAt) or nil.
function Desk:OpenCode()
    local t = now()
    for _, d in ipairs(self:Store().done) do
        if d.op == "invite" and d.ok and d.code and (not d.expiresAt or d.expiresAt > t) then return d.code, d.expiresAt end
    end
    return nil
end

-- Whether an accept answered lately said the alliance is in another world (the chat may not reach it).
function Desk:OtherWorld()
    for _, d in ipairs(self:Store().done) do
        if d.op == "accept" and d.ok and d.otherWorld then return true end
    end
    return false
end

-- The invites named for this guild, still open, less the ones declined here (the site has no "decline": an invite
-- left alone expires).
function Desk:Invites()
    local desk = self:Current()
    local s, t, out = self:Store(), now(), {}
    for _, inv in ipairs(desk and desk.invites or {}) do
        if inv.expiresAt > t and not s.declined[inv.id] then out[#out + 1] = inv end
    end
    return out
end

-- The invites this guild's alliance sent and that are still open, less the ones a revoke waits for: { { id, guild?,
-- open?, expiresAt } }.
function Desk:Sent()
    local desk = self:Current()
    local s, t, out, gone = self:Store(), now(), {}, {}
    for _, r in ipairs(s.list) do
        if r.op == "revoke" and r.invite then gone[r.invite] = true end
    end
    for _, inv in ipairs(desk and desk.sent or {}) do
        if inv.expiresAt > t and not gone[inv.id] then out[#out + 1] = inv end
    end
    return out
end

function Desk:Decline(id)
    if type(id) == "string" then
        self:Store().declined[id] = now()
        self:_Notify()
    end
end

----------------------------------------------------------------------
-- Where this guild stands
----------------------------------------------------------------------
-- The site's alliance as this client holds it: { name, tag, leader, guilds, items, share } or nil.
function Desk:Site()
    local Link = GuildOS.AllianceLink
    local cfg = Link and Link:Config()
    local site = cfg and cfg.site and GuildOS.db and GuildOS.db.allianceLinkSite
    if type(site) ~= "table" then return nil end
    return { name = site.name, tag = cfg.tag, leader = site.leader, guilds = site.guilds or {}, items = site.items, leadOffer = site.leadOffer,
             share = Link:Share(), version = site.version }
end

-- The screen's state: { mode, site, leader, family, familyInAlliance, pasted, code }.
--   mode  "none" (no alliance), "invited" (none, and an invite waits), "member", "leader"
--   family            this guild is in a family (Modules/Family.lua): family mode, configured on the site
--   familyInAlliance  and the family sits in an open alliance as one block
--   code              no site alliance read here, yet one is in force by its code alone (chat only): its name or tag
--   pasted            and that code was pasted by an officer; else it came from the guild master's note (#794)
function Desk:State()
    local Link = GuildOS.AllianceLink
    local F = GuildOS.Family
    local site = self:Site()
    local mine = GuildOS.Alliance and GuildOS.Alliance:MyGuildName()
    local out = { site = site, family = F ~= nil and F:Active() or false }
    if site then
        out.leader = site.leader ~= nil and mine ~= nil and GuildOS.SameGuildName(site.leader, mine)
        out.mode = out.leader and "leader" or "member"
        out.familyInAlliance = out.family and Link:CoversFamily() or false
    else
        local cfg = Link and Link:Active() and Link:Config() or nil
        out.code = cfg and (cfg.name or cfg.tag) or nil
        out.pasted = cfg ~= nil and Link:Source() == "pasted"
        out.mode = #self:Invites() > 0 and "invited" or "none"
    end
    return out
end

-- Where the companion stands for the desk: "on" (its block is read: requests go on the next upload), "off" (the
-- companion's switch is off in the game) or "none" (no block from it: not installed, or not running).
function Desk:CompanionState()
    local C = GuildOS.Companion
    if C and C.IsEnabled and not C:IsEnabled() then return "off" end
    local I = GuildOS.CompanionImport
    local block = I and I.GuildBlock and I:GuildBlock()
    return type(block) == "table" and "on" or "none"
end

----------------------------------------------------------------------
-- Words
----------------------------------------------------------------------
Desk.ITEM_LABEL = {
    chat = L["Chat (mirrored /g)"], room = L["Alliance room"], raids = L["Events and raids"],
    directory = L["Directory"], crafters = L["Crafters"], candidates = L["Candidates"], bans = L["Bans"],
    map = L["Map"],
}

-- Pure. A request in one line, as the screen lists it.
function Desk.Label(r)
    local op = r.op
    if op == "create" then return string.format(L["Create the alliance %s"], tostring(r.name or "?")) end
    if op == "invite" then
        return r.guild and string.format(L["Invite %s"], r.guild) or L["A code to invite a guild"]
    end
    if op == "accept" then return L["Accept the invite"] end
    if op == "leave" then return L["Leave the alliance"] end
    if op == "remove" then return string.format(L["Remove %s"], tostring(r.guild or "?")) end
    if op == "lead" then return string.format(L["Offer the lead to %s"], tostring(r.guild or "?")) end
    if op == "takeLead" then return L["Take the lead"] end
    if op == "items" then return L["The alliance's items"] end
    if op == "share" then return L["What this guild sends and receives"] end
    if op == "revoke" then return L["Cancel an invite"] end
    if op == "rotate" then return L["A new key for the alliance"] end
    if op == "dissolve" then return L["Dissolve the alliance"] end
    return tostring(op)
end

Desk.WHY = {
    ["not-yours"]     = L["Only the guild master can change the alliance from the game."],
    ["family-block"]  = L["The family's main guild decides for the whole family."],
    ["already-in"]    = L["This guild is already in an alliance."],
    ["full"]          = L["The alliance is full: 16 guilds at most."],
    ["bad-name"]      = L["The name must be 2 to 48 characters."],
    ["bad-tag"]       = L["The tag must be 1 to 12 letters and numbers."],
    ["invite-gone"]   = L["The invite was used, cancelled or expired."],
    ["not-for-you"]   = L["That invite is for another guild."],
    ["leader-stays"]  = L["The leading guild cannot leave: hand over the lead or dissolve the alliance."],
    ["no-alliance"]   = L["This guild is not in an alliance."],
    ["no-guild"]      = L["guildos.me does not know this guild yet."],
    ["no-offer"]      = L["Nobody offered this guild the lead."],
    ["not-member"]    = L["That guild is not in the alliance."],
    ["other-game"]    = L["That alliance is in another game."],
    ["unknown-guild"] = L["guildos.me knows no guild by that name in this world."],
    ["stale"]         = L["It waited more than 7 days for the companion and was dropped."],
    ["failed"]        = L["guildos.me could not do it. Try again later."],
    ["full-queue"]    = L["Too many changes are waiting for the companion."],
    ["op"]            = L["That change cannot be sent."],
}

function Desk.WhyText(reason)
    return Desk.WHY[reason] or (type(reason) == "string" and string.format(L["Refused (%s)."], reason))
        or L["guildos.me could not do it. Try again later."]
end

----------------------------------------------------------------------
-- Lifecycle
----------------------------------------------------------------------
Desk.listeners = {}
function Desk:OnChange(fn)
    if type(fn) == "function" then self.listeners[#self.listeners + 1] = fn end
end

function Desk:_Notify()
    for _, fn in ipairs(self.listeners) do pcall(fn) end
end

-- Whether to tell this officer, once, that the family is the Alliance's family mode now (#617, the mock's section 5).
function Desk:FamilyMovedDue()
    local F, db = GuildOS.Family, GuildOS.db
    return db ~= nil and not db.familyMovedSeen and F ~= nil and F:Active() and GuildOS:IsOfficer() and true or false
end

function Desk:FamilyMovedSeen()
    if GuildOS.db then GuildOS.db.familyMovedSeen = true end
    self:_Notify()
end

-- The line in the chat, out of combat and out of an instance (#612): once; the card in Manage stays until "Got it".
function Desk:_TellFamilyMoved()
    if not self:FamilyMovedDue() or GuildOS.db.familyMovedTold then return end
    if GuildOS.Compat.InCombat and GuildOS.Compat.InCombat() then return end
    if IsInInstance then
        local ok, inside = pcall(IsInInstance)
        if ok and inside then return end
    end
    GuildOS.db.familyMovedTold = true
    GuildOS:Print(L["The family is now the Alliance's family mode. Nothing changes for your guild, and it stays free. It lives in Salão › Alliance now."])
end

function Desk:Initialize()
    -- The answers are read once the inbox is (its block is decoded on demand): a moment after the login.
    GuildOS.Compat.After(20, function()
        GuildOS:SafeCall(Desk.Reconcile, Desk)
        GuildOS:SafeCall(Desk._TellFamilyMoved, Desk)
    end)
end
