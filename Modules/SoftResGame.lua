----------------------------------------------------------------------
-- Guild OS — Soft reserves in the game (issue #544, specs/softres-game)
--
-- The loot master or the raid leader opens a reserve window for a raid; raiders with GuildOS pick their items
-- from that raid's loot list (UI/SoftResPicker.lua), raiders without it whisper "!sr [item]". The host's client
-- keeps the book and tells the raid; every client keeps a copy, so the tooltips, the loot window and the rolls
-- read the game's reserves beside the imported sheet's or the site's (SoftRes:ActiveItems).
--
-- Messages, all under PREFIX on the RAID channel:
--   OPEN|id|raid|max|endsAt|0or1   host -> raid: the window (endsAt in server time, 0 = until closed; 1 = open)
--   HAS|id|name|class|ids          host -> raid: one raider's accepted reserves (comma separated item ids)
--   NO|id|name|why                 host -> raid: a pick it refused, for that raider's client to say
--   CLOSE|id                       host -> raid: the window closed (the reserves stay for the night)
--   PICK|id|ids                    raider -> host: the whole list the raider wants (replaces theirs)
--   ASK|id                         raider -> host: send the book again (a late joiner, a /reload)
-- OPEN, HAS, NO and CLOSE are read only from the raid's leader or master looter; PICK and ASK only by the host.
----------------------------------------------------------------------
-- Not on retail, which is personal loot only (ADR-0026).
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
if GuildOS.Client.isRetail then return end
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end

local Game = {}
GuildOS.SoftResGame = Game
local L = GuildOS.L

Game.PREFIX = "GuildOSSR"
Game.MAX_PICKS = 5
Game.DEFAULT_PICKS = 2
Game.DURATIONS = { 10, 20, 30, 60, 0 }   -- minutes; 0 = until the host closes it
Game.DEFAULT_MINUTES = 20
Game.ASK_GAP = 15                         -- seconds between two answers to ASK
Game.CHAT_LINE = 255
Game.PICK_WAIT = 10                       -- seconds a raider's PICK waits for the host's HAS

local version = 0                         -- bumps on every change of the book (SoftRes's merge cache)

local function now() return GetServerTime() end
local function lower(s) return strlower(s or "") end

-- Whether two names are one raider: the same, or on WoW: Forever one of them the other's first name alone (a sheet
-- may name "Ana" whom the raid calls "Ana Lima").
local function sameRaider(a, b)
    a, b = lower(a), lower(b)
    if a == b then return true end
    if a == "" or b == "" then return false end
    if not a:find(" ", 1, true) then return b:match("^(%S+) ") == a end
    if not b:find(" ", 1, true) then return a:match("^(%S+) ") == b end
    return false
end
Game.SameRaider = sameRaider

----------------------------------------------------------------------
-- The raids' loot (Data/SoftResLoot*.lua)
----------------------------------------------------------------------
function Game:Raids()
    local data = GuildOS.SoftResLoot
    return data and data.raids or {}
end

function Game:Raid(key)
    for _, r in ipairs(self:Raids()) do
        if r.key == key then return r end
    end
    return nil
end

-- itemId -> boss name, for the raid `key`.
function Game:RaidItems(key)
    local r = self:Raid(key)
    if not r then return {} end
    if r._set then return r._set end
    local set = {}
    for _, b in ipairs(r.bosses or {}) do
        for _, id in ipairs(b.items or {}) do
            if not set[id] then set[id] = b.name end
        end
    end
    r._set = set
    return set
end

-- The item's name and quality: the client's when it knows the item, else the list's English one.
function Game:ItemInfo(id)
    local name, link, quality = GuildOS.Compat.GetItemInfo(id)
    local data = GuildOS.SoftResLoot and GuildOS.SoftResLoot.items[id]
    if name then return name, quality or (data and data[2]) or 4, link end
    if data then return data[1], data[2] or 4, nil end
    return "Item #" .. tostring(id), 1, nil
end

-- The raid this character stands in, as a key of the list, or nil.
function Game:CurrentRaidKey()
    if not GetInstanceInfo then return nil end
    local _, instanceType, _, _, _, _, _, instanceID = GetInstanceInfo()
    if instanceType ~= "raid" then return nil end
    local RT = GuildOS.RaidTracker
    local key = RT and RT.RaidKeyOf and RT:RaidKeyOf(instanceID)
    return key and self:Raid(key) and key or nil
end

----------------------------------------------------------------------
-- The book: GuildOSDB.softResGame, the host's and every raider's copy.
-- { id, raid, max, endsAt, open, host, openedAt, picks = { [lower name] = { name, class, items = { ids } } } }
----------------------------------------------------------------------
function Game:Book()
    return GuildOS.db and GuildOS.db.softResGame
end

function Game:Version() return version end

local function changed()
    version = version + 1
    if GuildOS.softResRefresh then GuildOS:SafeCall(GuildOS.softResRefresh) end
    if GuildOS.softResPickerRefresh then GuildOS:SafeCall(GuildOS.softResPickerRefresh) end
end
Game._Changed = changed

-- Whether the book still counts: the night it was opened, in the window the other sheets keep.
function Game:InForce(t)
    local b = self:Book()
    if not (b and b.id and b.openedAt) then return false end
    t = t or now()
    local LR = GuildOS.LootRule
    if t < b.openedAt then return true end
    if LR and LR.InWindow then return LR.InWindow(b.openedAt, t) and true or false end
    return t - b.openedAt < 12 * 3600
end

-- Whether raiders may still pick: in force, opened, and before its end.
function Game:IsOpen(t)
    local b = self:Book()
    if not (b and b.open and self:InForce(t)) then return false end
    t = t or now()
    return (tonumber(b.endsAt) or 0) == 0 or t < b.endsAt
end

-- The book's picks as SoftRes keeps a sheet: itemId -> { { name, class, note, plusOnes, game } }, or nil when none.
local function asSheet(b)
    local out, any = {}, false
    for _, p in pairs(b.picks or {}) do
        for _, id in ipairs(p.items or {}) do
            out[id] = out[id] or {}
            table.insert(out[id], { name = p.name, class = p.class or "", note = "", plusOnes = 0, game = true })
            any = true
        end
    end
    return any and out or nil
end

-- The game's reserves while the book is in force (SoftRes:ActiveItems), kept until the book changes.
local itemsCache = { version = -1, items = nil }
function Game:Items()
    if not self:InForce() then return nil end
    local b = self:Book()
    if itemsCache.version == version and itemsCache.book == b then return itemsCache.items end
    itemsCache.version, itemsCache.book, itemsCache.items = version, b, asSheet(b)
    return itemsCache.items
end

-- The book's reserves when it was opened between `from` and `to` (server times), in force or not: the points read
-- a night's sheet after it (Points.lua, SR+). nil otherwise.
function Game:ItemsOpenedIn(from, to)
    local b = self:Book()
    if not (b and b.openedAt and b.openedAt >= from and b.openedAt <= to) then return nil end
    return asSheet(b)
end

-- What the raider `name` holds in the game's book.
function Game:PicksOf(name)
    local b = self:Book()
    -- This raider's own list while the host has not answered it yet: a second click builds on the first.
    if self.pending and b and self.pending.id == b.id and GuildOS:IsMySender(name) then return self.pending.items end
    local p = b and b.picks and b.picks[lower(name)]
    return p and p.items or {}
end

-- How many reserves `name` already holds on the sheet under the game's (the site's or the imported one).
function Game:BaseCount(name)
    local SR = GuildOS.SoftRes
    local base = SR and SR.BaseItems and SR:BaseItems()
    if not base then return 0 end
    local n = 0
    for _, list in pairs(base) do
        for _, e in ipairs(list) do
            if sameRaider(e.name, name) then n = n + 1; break end
        end
    end
    return n
end

-- How many items `name` may hold in the game's book.
function Game:RoomFor(name)
    local b = self:Book()
    local max = b and tonumber(b.max) or self.DEFAULT_PICKS
    return math.max(0, max - self:BaseCount(name))
end

----------------------------------------------------------------------
-- Who hosts
----------------------------------------------------------------------
local function lm() return GuildOS.LootMaster end

-- Whether this client may open a window: in a raid, its leader or its master looter.
function Game:CanHost()
    if not (IsInRaid and IsInRaid()) then return false end
    if UnitIsGroupLeader and UnitIsGroupLeader("player") then return true end
    local LM = lm()
    return LM and LM:IsMasterLooter() and true or false
end

-- The place in the raid of `sender` (LootMaster's reading of a whole name), or nil.
local function raidIndex(sender)
    local LM = lm()
    return LM and LM.SenderRaidIndex and LM:SenderRaidIndex(sender) or nil
end

-- Whether `sender` may speak for the window: the raid's leader or its master looter.
function Game:SenderIsHost(sender)
    local idx = raidIndex(sender)
    if not idx then return false end
    local _, rank = GetRaidRosterInfo(idx)
    if rank == 2 then return true end
    local LM = lm()
    return LM and LM:IsFromMasterLooter(sender) and true or false
end

-- Whether this client holds the book as its host.
function Game:AmHost()
    local b = self:Book()
    return b and b.host and GuildOS:IsMySender(b.host) and self:CanHost() or false
end

local function me() return GuildOS.Compat.PlayerName() or "" end

----------------------------------------------------------------------
-- Sending
----------------------------------------------------------------------
function Game:Send(msg)
    if not (IsInRaid and IsInRaid()) then return end
    GuildOS.Compat.SendAddonMessage(self.PREFIX, msg, "RAID", nil, "NORMAL")
end

-- A line in the raid's chat from a click (Open, Post to raid).
local function raidChat(msg)
    local LM = lm()
    if LM and LM.SafeSendChat then LM:SafeSendChat(msg, "RAID") else GuildOS:Print(msg) end
end

-- A line from a timer or an event: WoW: Forever drops those (Compat.NeedsClick), so there only the host reads it.
local function raidChatAuto(msg)
    local LM = lm()
    if LM and LM.SafeSendChatAuto then LM:SafeSendChatAuto(msg, "RAID") else GuildOS:Print(msg) end
end

-- An answer to a "!sr" whisper: whispered where the game lets an event whisper, printed for the host elsewhere.
function Game:Reply(to, msg)
    if GuildOS.Compat.NeedsHardware and GuildOS.Compat.NeedsHardware("whisper") then
        GuildOS:Print("|cff888888[>" .. tostring(to) .. "]|r " .. msg)
        return
    end
    SendChatMessage(msg, "WHISPER", nil, to)
end

local function idsText(items) return table.concat(items or {}, ",") end
local function parseIds(text)
    local out = {}
    for n in tostring(text or ""):gmatch("%d+") do
        local id = tonumber(n)
        if id and id > 0 and #out < Game.MAX_PICKS then out[#out + 1] = id end
    end
    return out
end
Game._ParseIds = parseIds

function Game:SendOpen()
    local b = self:Book()
    if not b then return end
    self:Send(string.format("OPEN|%s|%s|%d|%d|%d", b.id, b.raid, b.max, tonumber(b.endsAt) or 0, b.open and 1 or 0))
end

function Game:SendHas(p)
    local b = self:Book()
    if not (b and p) then return end
    self:Send(string.format("HAS|%s|%s|%s|%s", b.id, p.name, p.class or "", idsText(p.items)))
end

function Game:SendBook()
    local b = self:Book()
    if not b then return end
    self:SendOpen()
    for _, p in pairs(b.picks or {}) do self:SendHas(p) end
end

----------------------------------------------------------------------
-- Hosting
----------------------------------------------------------------------
local function newId() return string.format("%06X", math.random(0, 0xFFFFFF)) end

-- Opens (or opens again) the window for `raidKey`: `max` reserves a raider, `minutes` long (0 = until closed).
-- From a click. Reopening the same raid's book the same night keeps its reserves.
function Game:Open(raidKey, max, minutes)
    if not self:CanHost() then return nil, L["Only the raid leader or the master looter can open soft reserves."] end
    if not self:Raid(raidKey) then return nil, L["Pick a raid first."] end
    local SR = GuildOS.SoftRes
    if SR and SR.Hidden and SR:Hidden() then
        return nil, L["The site hides tonight's reserve sheet: open reserves there."]
    end
    max = math.max(1, math.min(self.MAX_PICKS, math.floor(tonumber(max) or self.DEFAULT_PICKS)))
    minutes = math.max(0, math.floor(tonumber(minutes) or 0))
    local t = now()
    local b = self:Book()
    if b and self:IsOpen(t) and b.host and not GuildOS:IsMySender(b.host) then
        return nil, string.format(L["%s already opened soft reserves in this raid."], GuildOS:ShortName(b.host) or b.host)
    end
    if not (b and b.raid == raidKey and self:InForce(t)) then
        b = { id = newId(), raid = raidKey, openedAt = t, picks = {} }
        GuildOS.db.softResGame = b
    end
    b.max, b.open, b.host = max, true, me()
    b.endsAt = minutes > 0 and (t + minutes * 60) or 0
    self:SendBook()
    local raid = self:Raid(raidKey).name
    local until_ = minutes > 0 and string.format(L["for %d min"], minutes) or L["until the loot master closes them"]
    raidChat(string.format(L["[SR] Soft reserves open for %s: %d per player, %s. With GuildOS: /gos sr. Without: whisper me !sr [item]."],
        raid, max, until_))
    if minutes > 0 then
        local id = b.id
        GuildOS.Compat.After(minutes * 60 + 1, function()
            local cur = self:Book()
            if cur and cur.id == id and cur.open and (tonumber(cur.endsAt) or 0) > 0 and now() >= cur.endsAt then
                self:Close(true)
            end
        end)
    end
    changed()
    return true
end

-- Closes the window; the reserves stay. `auto`: the timer's, with no click behind it.
function Game:Close(auto, lostRole)
    local b = self:Book()
    if not (b and b.open) then return false end
    -- Only its host closes a window; a host who lost the lead or the loot closes it on the way out.
    if not (self:AmHost() or (lostRole and b.host and GuildOS:IsMySender(b.host))) then return false end
    b.open = false
    self:Send("CLOSE|" .. b.id)
    local players, items = 0, 0
    for _, p in pairs(b.picks or {}) do
        if #(p.items or {}) > 0 then players = players + 1; items = items + #p.items end
    end
    local line = string.format(L["[SR] Soft reserves closed: %d players, %d items."], players, items)
    if auto then raidChatAuto(line) else raidChat(line) end
    changed()
    return true
end

-- Takes `wanted` (item ids) as the whole list of the raider `sender`. Returns the accepted list and, when some
-- were dropped, why ("closed", "raid", "list", "limit").
function Game:Accept(sender, wanted)
    local b = self:Book()
    if not (b and self:IsOpen()) then return nil, "closed" end
    local idx = raidIndex(sender)
    if not idx then return nil, "raid" end
    local name, _, _, _, _, class = GetRaidRosterInfo(idx)
    local whole = GuildOS.Compat.UnitWholeName and GuildOS.Compat.UnitWholeName("raid" .. idx) or name
    whole = whole or name or sender
    local set = self:RaidItems(b.raid)
    local room = self:RoomFor(whole)
    local out, seen, why = {}, {}, nil
    for _, id in ipairs(wanted or {}) do
        if not set[id] then
            why = why or "list"
        elseif not seen[id] then
            if #out >= room then
                why = "limit"
            else
                seen[id] = true
                out[#out + 1] = id
            end
        end
    end
    b.picks = b.picks or {}
    local p = { name = whole, class = lower(class), items = out }
    b.picks[lower(whole)] = p
    self:SendHas(p)
    if why then self:Send(string.format("NO|%s|%s|%s", b.id, whole, why)) end
    changed()
    return out, why
end

local WHY = {
    closed = "Soft reserves are closed.",
    raid = "Only raid members can reserve.",
    list = "That item does not drop in this raid.",
    limit = "You are at your soft reserve limit.",
}
function Game:WhyText(why) return L[WHY[why] or "Soft reserves are closed."] end

-- This raider's picks: the host takes them at once, anybody else asks the host.
function Game:Pick(items)
    local b = self:Book()
    if not (b and self:IsOpen()) then return nil, self:WhyText("closed") end
    if self:AmHost() then
        local _, why = self:Accept(me(), items)
        return true, why and self:WhyText(why) or nil
    end
    self:Send(string.format("PICK|%s|%s", b.id, idsText(items)))
    local pending = { id = b.id, items = items }
    self.pending = pending
    changed()
    -- No answer: the host left or lost the lead. Said, and the list goes back to what the host holds.
    GuildOS.Compat.After(self.PICK_WAIT, function()
        if self.pending == pending then
            self.pending = nil
            GuildOS:Print(L["The soft reserve host did not answer. Your reserves are as the raid last heard them."])
            changed()
        end
    end)
    return true
end

-- Toggles one item in this raider's own list. Returns true, or nil and why not.
function Game:Toggle(id)
    local mine = {}
    local had = false
    for _, x in ipairs(self:PicksOf(me())) do
        if x == id then had = true else mine[#mine + 1] = x end
    end
    if not had then
        if #mine >= self:RoomFor(me()) then return nil, self:WhyText("limit") end
        mine[#mine + 1] = id
    end
    return self:Pick(mine)
end

----------------------------------------------------------------------
-- "!sr" whispers, for raiders without GuildOS (host only)
----------------------------------------------------------------------
-- The raid's items whose name holds `text`: an exact name alone wins.
function Game:FindByName(text)
    local b = self:Book()
    local want = lower(text):gsub("^%s+", ""):gsub("%s+$", "")
    if not b or want == "" then return {} end
    local exact, found = {}, {}
    for id in pairs(self:RaidItems(b.raid)) do
        local name = self:ItemInfo(id)
        local data = GuildOS.SoftResLoot and GuildOS.SoftResLoot.items[id]
        local en = data and data[1]
        if lower(name) == want or lower(en) == want then
            exact[#exact + 1] = id
        elseif lower(name):find(want, 1, true) or (en and lower(en):find(want, 1, true)) then
            found[#found + 1] = id
        end
    end
    table.sort(exact); table.sort(found)
    return #exact > 0 and exact or found
end

local function namesOf(ids)
    local out = {}
    for _, id in ipairs(ids) do out[#out + 1] = (Game:ItemInfo(id)) end
    return table.concat(out, ", ")
end

-- A whisper to the host: true when it was a "!sr" one (answered), false otherwise.
function Game:OnWhisper(text, sender)
    if type(text) ~= "string" or GuildOS.Compat.IsSecret(text, sender) then return false end
    local rest = text:match("^%s*![Ss][Rr]%s*(.-)%s*$")
    if not rest then return false end
    if not self:AmHost() then return false end
    local b = self:Book()
    local who = GuildOS:ShortName(sender) or sender
    if not self:IsOpen() then
        self:Reply(who, self:WhyText("closed"))
        return true
    end
    local idx = raidIndex(sender)
    local whole = idx and GuildOS.Compat.UnitWholeName and GuildOS.Compat.UnitWholeName("raid" .. idx) or who
    local mine = self:PicksOf(whole)
    local room = self:RoomFor(whole)
    if rest == "" then
        self:Reply(who, #mine > 0 and string.format(L["Your soft reserves (%d/%d): %s"], #mine, room, namesOf(mine))
            or string.format(L["No soft reserves yet. Whisper !sr [item] (up to %d)."], room))
        return true
    end
    if lower(rest) == "clear" then
        self:Accept(sender, {})
        self:Reply(who, L["Your soft reserves were removed."])
        return true
    end
    local add = {}
    for id in rest:gmatch("|Hitem:(%d+)") do add[#add + 1] = tonumber(id) end
    if #add == 0 then
        local found = self:FindByName(rest)
        if #found == 0 then
            self:Reply(who, string.format(L["No item of %s matches \"%s\"."], self:Raid(b.raid).name, rest))
            return true
        elseif #found > 1 then
            local shown = {}
            for i = 1, math.min(4, #found) do shown[i] = found[i] end
            self:Reply(who, string.format(L["%d items match: %s. Link the item or type more of its name."], #found, namesOf(shown)))
            return true
        end
        add = found
    end
    local wanted = {}
    for _, id in ipairs(mine) do wanted[#wanted + 1] = id end
    for _, id in ipairs(add) do wanted[#wanted + 1] = id end
    local got, why = self:Accept(sender, wanted)
    if not got then
        self:Reply(who, self:WhyText(why))
    else
        local line = string.format(L["Your soft reserves (%d/%d): %s"], #got, room, #got > 0 and namesOf(got) or "-")
        if why then line = self:WhyText(why) .. " " .. line end
        self:Reply(who, line)
    end
    return true
end

----------------------------------------------------------------------
-- Receiving
----------------------------------------------------------------------
function Game:OnAddon(prefix, msg, channel, sender)
    if prefix ~= self.PREFIX then return end
    if GuildOS.Compat.IsSecret(msg, channel, sender) or type(msg) ~= "string" or type(sender) ~= "string" then return end
    if channel ~= "RAID" and channel ~= "RAID_LEADER" then return end
    if GuildOS:IsMySender(sender) then return end
    local cmd, rest = msg:match("^(%u+)|(.*)$")
    if not cmd then return end
    local b = self:Book()

    if cmd == "PICK" or cmd == "ASK" then
        if not (b and self:AmHost()) then return end
        local id, ids = rest:match("^(%x*)|?(.*)$")
        if cmd == "ASK" then
            -- "ASK|" from a raider who holds no book yet (a late joiner) asks for whatever is open.
            if id ~= b.id and id ~= "" then return end
            if id == "" and not self:IsOpen() then return end
            local t = GetTime()
            local next_ = (self.lastAnswer or -1e9) + self.ASK_GAP
            if next_ <= t then
                self.lastAnswer = t
                self:SendBook()
            elseif not self.answerArmed then
                -- One answer for every ask inside the gap, at its end: none is dropped.
                self.answerArmed = true
                GuildOS.Compat.After(next_ - t, function()
                    self.answerArmed = nil
                    self.lastAnswer = GetTime()
                    self:SendBook()
                end)
            end
            return
        end
        if id ~= b.id then return end
        self:Accept(sender, parseIds(ids))
        return
    end

    if not self:SenderIsHost(sender) then return end
    if cmd == "OPEN" then
        local id, raid, max, endsAt, open = rest:match("^(%x+)|([%w%-]+)|(%d+)|(%d+)|([01])$")
        if not id or not self:Raid(raid) then return end
        local fresh = not (b and b.id == id)
        -- A second host's window while another one's is open here: the first stays (the raid picks in one book).
        if fresh and b and self:IsOpen() and b.host and not sameRaider(GuildOS:ShortName(b.host), GuildOS:ShortName(sender)) then
            return
        end
        if fresh then
            b = { id = id, raid = raid, openedAt = now(), picks = {} }
            GuildOS.db.softResGame = b
        end
        local wasOpen = b.open and not fresh
        b.raid, b.max, b.endsAt, b.open, b.host = raid, tonumber(max), tonumber(endsAt), open == "1", sender
        changed()
        if b.open and not wasOpen and self.OnOpened then self:OnOpened() end
    elseif cmd == "HAS" then
        local id, name, class, ids = rest:match("^(%x+)|([^|]+)|([^|]*)|(.*)$")
        if not id then return end
        if not (b and b.id == id) then
            -- A book this client never heard opened (a /reload, a late join): ask for it once.
            self.asked = self.asked or {}
            if not self.asked[id] then
                self.asked[id] = true
                self:Send("ASK|" .. id)
            end
            return
        end
        b.picks = b.picks or {}
        b.picks[lower(name)] = { name = name, class = class, items = parseIds(ids) }
        if self.pending and GuildOS:IsMySender(name) then self.pending = nil end
        changed()
    elseif cmd == "NO" then
        local id, name, why = rest:match("^(%x+)|([^|]+)|(%a+)$")
        if id and b and b.id == id and lower(GuildOS:ShortName(name) or name) == lower(GuildOS:ShortName(me()) or me()) then
            GuildOS:Print(self:WhyText(why))
            self.pending = nil
            changed()
        end
    elseif cmd == "CLOSE" then
        if b and b.id == rest then
            b.open = false
            changed()
        end
    end
end

----------------------------------------------------------------------
-- Post to raid: the reserves, an item a line (from a click)
----------------------------------------------------------------------
function Game:PostLines()
    local SR = GuildOS.SoftRes
    local items = SR and SR:ActiveItems() or self:Items() or {}
    local ids = {}
    for id in pairs(items) do ids[#ids + 1] = id end
    table.sort(ids)
    local lines = {}
    for _, id in ipairs(ids) do
        local name, _, link = self:ItemInfo(id)
        local names = {}
        for _, e in ipairs(items[id]) do names[#names + 1] = e.name end
        local head = "[SR] " .. (link or name) .. ": "
        local LM = lm()
        local list = LM and LM.FitNames and LM:FitNames(names, self.CHAT_LINE - #head) or table.concat(names, ", ")
        lines[#lines + 1] = head .. list
    end
    return lines
end

function Game:PostToRaid()
    if not self:CanHost() then return nil, L["Only the raid leader or the master looter can open soft reserves."] end
    -- A sheet the site hides is never read out in the raid's chat.
    local SR = GuildOS.SoftRes
    if SR and SR.Hidden and SR:Hidden() then return nil, L["The soft reserve sheet is hidden: nothing was said in chat."] end
    local lines = self:PostLines()
    if #lines == 0 then return nil, L["No soft reserves to post."] end
    for _, line in ipairs(lines) do raidChat(line) end
    return true
end

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------
function Game:Initialize()
    if not GuildOS.db then return end
    if not self.frame then
        local f = CreateFrame("Frame")
        GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_ADDON")
        GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_WHISPER")
        GuildOS.Compat.RegisterEvent(f, "GROUP_ROSTER_UPDATE")
        f:SetScript("OnEvent", function(_, event, ...)
            if event == "CHAT_MSG_ADDON" then
                if (...) ~= Game.PREFIX then return end
                GuildOS:SafeCall(Game.OnAddon, Game, ...)
            elseif event == "CHAT_MSG_WHISPER" then
                GuildOS:SafeCall(Game.OnWhisper, Game, ...)
            else
                GuildOS:SafeCall(Game.OnRoster, Game)
            end
        end)
        GuildOS.Compat.RegisterAddonPrefix(self.PREFIX)
        self.frame = f
    end
    self:OnRoster()
end

-- On joining a raid whose book is still in force, ask its host for the latest.
function Game:OnRoster()
    local inRaid = IsInRaid and IsInRaid() or false
    local b = self:Book()
    if inRaid and not self.wasInRaid then
        -- Joining a raid: whatever window is open there (a book of ours still in force, or none yet).
        if not self:AmHost() then self:Send("ASK|" .. ((b and self:InForce() and b.id) or "")) end
    elseif inRaid and b and b.open and b.host and GuildOS:IsMySender(b.host) and not self:CanHost() then
        -- The host passed the lead or the loot: the window closes, or raiders would pick into nobody.
        self:Close(true, true)
    end
    self.wasInRaid = inRaid
end
