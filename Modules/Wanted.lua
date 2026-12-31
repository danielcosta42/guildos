----------------------------------------------------------------------
-- Guild OS - Wanted: members ask guildmates for items (issue #678, specs/wanted)
--
-- A member says what they want (20 Wool Cloth, 50 Iron Ore: crafted, farmed or bought) and how many. Every
-- guildmate with GuildOS sees it; one who carries the item sends it by mail or trade from the Wanted screen.
-- The author's own client counts what arrives (bags and bank, GetItemCount) and lowers the want, crediting who
-- sent it: the sender of the mail just opened, the partner of the trade just done, the guild bank while it is
-- open, else the author (a loot, a purchase, a craft). At zero the want is filled.
--
-- Only the author changes a want: the author is always the sender, never what a message says. A guildmate's
-- mail sent from the screen is announced as "on the way" until the author credits them.
--
--   domain "wanted" (GUILD only)
--   new  { id, item, n, note, ts }        upd { id, n, got, st, by, note, at }
--   sent { id, n, at }                    ask {}          have { l = { wants } }
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local Wanted = {}
GuildOS.Wanted = Wanted

local L = GuildOS.L
local Compat = GuildOS.Compat
local DOMAIN = "wanted"

Wanted.OPEN_PER  = 10                -- open wants one member may have
Wanted.MAX_N     = 10000             -- items in one want
Wanted.NOTE_MAX  = 80                -- bytes of a note
Wanted.OPEN_DAYS = 30                -- an open want nobody filled expires
Wanted.KEEP_DAYS = 7                 -- a closed want is kept this long
Wanted.WAY_DAYS  = 3                 -- a mail "on the way" is forgotten after this
Wanted.MAX       = 300               -- wants kept at most
Wanted.HAVE_MAX  = 30                -- wants in one answer to a login
Wanted.BY_MAX    = 20                -- givers credited on one want
Wanted.FUTURE    = 300               -- seconds a peer's clock may run ahead
Wanted.ANSWER_EVERY = 120            -- at most one answer to logins every two minutes
Wanted.ARM_DELAY = 10                -- seconds after login before what arrives counts (the bank comes in late)
Wanted.SOURCE_WINDOW = 6             -- seconds a mail opened or a trade done names who sent what arrives
Wanted.SELF  = "@self"               -- credited: the author got it themselves (a loot, a purchase, a craft)
Wanted.BANK  = "@bank"               -- credited: taken out of the guild bank
local MAX_ITEM_ID = 10000000

local STATES = { open = true, done = true, cancelled = true }

local function now() return (GetServerTime and GetServerTime()) or time() end

local function store()
    local db = GuildOS.db
    db.wanted = db.wanted or {}
    return db.wanted
end
Wanted.Store = store

local function keyOf(name)
    if type(name) ~= "string" or name == "" then return nil end
    return GuildOS:KeyOfRosterName(name)
end
Wanted.KeyOf = keyOf

function Wanted:MyKey()
    return GuildOS:GetPlayerKey(Compat.PlayerName(), GetRealmName and GetRealmName())
end

-- The name to whisper, mail or trade: the realm only when it is not mine.
function Wanted.NameOf(key)
    if key == Wanted.SELF then return L["themselves"] end
    if key == Wanted.BANK then return L["the guild bank"] end
    if type(key) ~= "string" then return "?" end
    local name, realm = key:match("^([^-]+)-(.+)$")
    if not name then return key end
    local mine = GuildOS:RealmName()
    if mine and (realm == mine or realm == mine:gsub("[%s%-]", "")) then return name end
    return key
end

local function cleanText(v, max)
    if type(v) ~= "string" then return nil end
    v = v:gsub("[%c|]", "")
    v = v:match("^%s*(.-)%s*$")
    if GuildOS.CutBytes then v = GuildOS:CutBytes(v, max) else v = v:sub(1, max) end
    if v == "" then return nil end
    return v
end

local function int(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= v or v % 1 ~= 0 or v < lo or v > hi then return nil end
    return v
end

local function clampTime(v, t)
    return math.min(GuildOS.Finite(v) or t, t + Wanted.FUTURE)
end

-- Who was credited: { [member key or SELF or BANK] = count }, cleaned and capped.
local function cleanBy(t, cap)
    local out, n = {}, 0
    if type(t) ~= "table" then return out end
    for k, v in pairs(t) do
        local key = (k == Wanted.SELF or k == Wanted.BANK) and k or keyOf(cleanText(k, 60))
        local c = int(v, 1, cap)
        if key and c and n < Wanted.BY_MAX then
            out[key] = c
            n = n + 1
        end
    end
    return out
end

-- A want as it may be kept, or nil. `who`, when given, is its author (the sender), whatever the message says.
local function clean(v, who)
    if type(v) ~= "table" then return nil end
    local id = cleanText(v.id, 20)
    local item = int(v.item, 1, MAX_ITEM_ID - 1)
    local n = int(v.n, 1, Wanted.MAX_N)
    who = who or keyOf(cleanText(v.who, 60))
    if not (id and item and n and who) then return nil end
    local t = now()
    local w = {
        id = id, who = who, item = item, n = n,
        got = math.min(n, int(v.got or 0, 0, Wanted.MAX_N) or 0),
        note = cleanText(v.note, Wanted.NOTE_MAX),
        st = STATES[v.st] and v.st or "open",
        by = cleanBy(v.by, n),
        ts = clampTime(v.ts, t),
        way = {},
    }
    w.at = clampTime(v.at, t)
    if w.st == "open" and w.got >= w.n then w.st = "done" end
    return w
end
Wanted.Clean = clean

-- A want's state as it reads: an open want nobody filled in OPEN_DAYS has expired.
function Wanted.StateOf(w, t)
    if w.st == "open" and (t or now()) - (w.ts or 0) > Wanted.OPEN_DAYS * 86400 then return "expired" end
    return w.st
end

function Wanted.IsOpen(w, t) return Wanted.StateOf(w, t) == "open" end

-- How many are still wanted.
function Wanted.Left(w) return math.max(0, (w.n or 0) - (w.got or 0)) end

-- How many are on the way (mails sent from the screen, not yet credited), in all.
function Wanted.OnTheWay(w, t)
    t = t or now()
    local n = 0
    for _, x in pairs(w.way or {}) do
        if t - (x.at or 0) <= Wanted.WAY_DAYS * 86400 then n = n + (x.n or 0) end
    end
    return math.min(n, Wanted.Left(w))
end

local function openCount(who, t)
    local n = 0
    t = t or now()
    for _, w in pairs(store()) do
        if w.who == who and Wanted.IsOpen(w, t) then n = n + 1 end
    end
    return n
end

function Wanted:Get(id) return store()[id] end

-- The open want of `who` for `item`, if any.
function Wanted:OpenFor(who, item)
    local t = now()
    for _, w in pairs(store()) do
        if w.who == who and w.item == item and Wanted.IsOpen(w, t) then return w end
    end
end

----------------------------------------------------------------------
-- The rule: one change, by `by` (a member key). Returns the want changed, or nil when `by` may not make it.
-- Used for my own changes and for every message alike.
----------------------------------------------------------------------
function Wanted:Apply(act, data, by)
    if type(data) ~= "table" or not by then return nil end
    local wants = store()
    local t = now()
    local at = clampTime(data.at, t)

    if act == "new" then
        local w = clean(data, by)
        if not w or wants[w.id] or openCount(by, t) >= self.OPEN_PER then return nil end
        if self:OpenFor(by, w.item) then return nil end   -- one open want per item: more is an update
        w.st, w.got, w.by = "open", 0, {}
        w.at = w.ts
        wants[w.id] = w
        self:Prune()
        return w
    end

    local w = wants[cleanText(data.id, 20) or ""]
    if not w then return nil end

    if act == "upd" then
        if by ~= w.who or at <= (w.at or 0) then return nil end
        local n = int(data.n, 1, self.MAX_N) or w.n
        local got = math.min(n, int(data.got or w.got, 0, self.MAX_N) or w.got)
        local st = STATES[data.st] and data.st or w.st
        if st == "open" and got >= n then st = "done" end
        local before = w.by or {}
        w.by = cleanBy(data.by, n)
        -- A giver now credited further: their mail arrived, so it is no longer on the way.
        for k, c in pairs(w.by) do
            local x = w.way and w.way[k]
            if x and c > (before[k] or 0) and (x.at or 0) <= at then w.way[k] = nil end
        end
        w.n, w.got, w.st = n, got, st
        if data.note ~= nil then w.note = cleanText(data.note, self.NOTE_MAX) end
        if st ~= "open" then w.way = {} end
        w.at = at
        return w
    elseif act == "sent" then
        if by == w.who or not Wanted.IsOpen(w, t) then return nil end
        local n = int(data.n, 1, self.MAX_N)
        if not n then return nil end
        w.way = w.way or {}
        local x = w.way[by]
        -- Two mails from one giver before the author credits either: both are on the way.
        if x and t - (x.at or 0) <= self.WAY_DAYS * 86400 then n = n + (x.n or 0) end
        w.way[by] = { n = math.min(n, self.MAX_N), at = at }
        return w
    end
    return nil
end

-- Closed and expired wants go after KEEP_DAYS; past MAX the closed ones go first, then the oldest.
function Wanted:Prune()
    local wants = store()
    local t = now()
    local cutoff = t - self.KEEP_DAYS * 86400
    local list = {}
    for id, w in pairs(wants) do
        if not Wanted.IsOpen(w, t) and (w.at or 0) < cutoff then
            wants[id] = nil
        else
            for k, x in pairs(w.way or {}) do
                if t - (x.at or 0) > self.WAY_DAYS * 86400 then w.way[k] = nil end
            end
            list[#list + 1] = w
        end
    end
    if #list > self.MAX then
        table.sort(list, function(a, b)
            local aa, ba = Wanted.IsOpen(a, t), Wanted.IsOpen(b, t)
            if aa ~= ba then return not aa end
            return (a.at or 0) < (b.at or 0)
        end)
        for i = 1, #list - self.MAX do wants[list[i].id] = nil end
    end
end

----------------------------------------------------------------------
-- Lists
----------------------------------------------------------------------
-- How many of an item I carry in my bags (what I can send now).
function Wanted:Carried(item)
    if GuildOS.SelfFound and GuildOS.SelfFound:Me() then return 0 end   -- nothing of theirs can be sent (issue #788)
    return tonumber(Compat.GetItemCount(item)) or 0
end

local function itemName(item)
    local name = Compat.GetItemInfo(item)
    return name
end

-- Whether a want matches a filter text: part of its author's name or of its item's name, any case.
function Wanted.Matches(w, text)
    if type(text) ~= "string" or text == "" then return true end
    text = text:lower()
    if (Wanted.NameOf(w.who) or ""):lower():find(text, 1, true) then return true end
    local name = itemName(w.item)
    return name ~= nil and name:lower():find(text, 1, true) ~= nil
end

-- The wants to show. view: "all", "mine" (I asked), "have" (others' open wants for what I carry).
-- `text` filters by player or item name. Open first (the ones I can help with first), then the newest.
function Wanted:Rows(view, text)
    local me, t, rows = self:MyKey(), now(), {}
    for _, w in pairs(store()) do
        local open = Wanted.IsOpen(w, t)
        local take
        if view == "mine" then
            take = w.who == me
        elseif view == "have" then
            take = open and w.who ~= me and self:Carried(w.item) > 0
        else
            take = open or w.who == me
        end
        if take and Wanted.Matches(w, text) then rows[#rows + 1] = w end
    end
    local can = {}
    for _, w in ipairs(rows) do can[w.id] = w.who ~= me and Wanted.IsOpen(w, t) and self:Carried(w.item) > 0 end
    table.sort(rows, function(a, b)
        local oa, ob = Wanted.IsOpen(a, t), Wanted.IsOpen(b, t)
        if oa ~= ob then return oa end
        if can[a.id] ~= can[b.id] then return can[a.id] end
        if (a.ts or 0) ~= (b.ts or 0) then return (a.ts or 0) > (b.ts or 0) end
        return a.id < b.id
    end)
    return rows
end

-- Counts for the screen's numbers: open wants in the guild, and how many of them I can help with.
function Wanted:Counts()
    local me, t, open, can = self:MyKey(), now(), 0, 0
    for _, w in pairs(store()) do
        if Wanted.IsOpen(w, t) then
            open = open + 1
            if w.who ~= me and self:Carried(w.item) > 0 then can = can + 1 end
        end
    end
    return open, can
end

-- Who wants an item, for its tooltip: { { who, left } }, the most first.
function Wanted:WantersOf(item)
    local t, out = now(), {}
    for _, w in pairs(store()) do
        if w.item == item and Wanted.IsOpen(w, t) and Wanted.Left(w) > 0 then
            out[#out + 1] = { who = w.who, left = Wanted.Left(w) }
        end
    end
    table.sort(out, function(a, b)
        if a.left ~= b.left then return a.left > b.left end
        return a.who < b.who
    end)
    return out
end

-- The credits of a want as a line: "Bob 10 · themselves 4".
function Wanted.CreditText(w)
    local list = {}
    for k, c in pairs(w.by or {}) do list[#list + 1] = { k = k, c = c } end
    table.sort(list, function(a, b)
        if a.c ~= b.c then return a.c > b.c end
        return a.k < b.k
    end)
    local parts = {}
    for _, x in ipairs(list) do parts[#parts + 1] = string.format("%s %d", Wanted.NameOf(x.k), x.c) end
    return table.concat(parts, " · ")
end

----------------------------------------------------------------------
-- My own actions
----------------------------------------------------------------------
local counter = 0
local function newId()
    counter = counter + 1
    return string.format("W%X%03X%02X", now(), math.random(0, 0xFFF), counter % 256)
end

local function itemText(item)
    local _, link = Compat.GetItemInfo(item)
    return link or ("item:" .. tostring(item))
end
Wanted.ItemText = itemText

function Wanted:Refresh()
    if self.uiRefresh then GuildOS:SafeCall(self.uiRefresh) end
end

local function publish(act, data)
    if GuildOS.SyncService then GuildOS.SyncService:Publish(DOMAIN, act, data) end
end

-- The item a typed or pasted text names: a link, an id, or the name of an item the client knows. nil when none.
function Wanted.ParseItem(text)
    if type(text) ~= "string" then return nil end
    text = text:match("^%s*(.-)%s*$")
    if text == "" then return nil end
    local id = tonumber(text:match("item:(%d+)")) or tonumber(text:match("^(%d+)$"))
    if not id then
        local _, link = Compat.GetItemInfo(text)
        id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
    end
    if not id and GuildOS.GuildBank and GuildOS.GuildBank.ParseItemInput then
        local ok, bankId = pcall(GuildOS.GuildBank.ParseItemInput, GuildOS.GuildBank, text)
        id = ok and bankId or nil
    end
    return int(id, 1, MAX_ITEM_ID - 1)
end

-- My own update of want `w`, sent.
function Wanted:Update(w, changes)
    local data = { id = w.id, n = w.n, got = w.got, st = w.st, by = w.by, note = w.note, at = math.max(now(), (w.at or 0) + 1) }
    for k, v in pairs(changes or {}) do data[k] = v end
    local me = self:MyKey()
    if not self:Apply("upd", data, me) then return nil end
    publish("upd", data)
    self:Rebase(w.item)
    self:Refresh()
    return w
end

-- Ask the guild for `n` of an item, with an optional note. An item I already want: the count is added to it.
-- Returns the want, or nil and why.
function Wanted:Post(item, n, note)
    item = int(item, 1, MAX_ITEM_ID - 1)
    if not item then return nil, L["That names no item."] end
    local barred = GuildOS.SelfFound and GuildOS.SelfFound:MyBar()
    if barred then return nil, barred end
    n = math.max(1, math.min(self.MAX_N, math.floor(tonumber(n) or 1)))
    local me = self:MyKey()
    local mine = self:OpenFor(me, item)
    if mine then
        local w = self:Update(mine, { n = math.min(self.MAX_N, mine.n + n), note = cleanText(note, self.NOTE_MAX) or mine.note })
        return w, nil, true
    end
    if openCount(me) >= self.OPEN_PER then
        return nil, string.format(L["You already have %d open wants."], openCount(me))
    end
    local t = now()
    local data = { id = newId(), item = item, n = n, note = cleanText(note, self.NOTE_MAX), ts = t, at = t }
    local w = self:Apply("new", data, me)
    if not w then return nil, L["The want could not be posted."] end
    publish("new", data)
    self:Rebase(item)
    self:Refresh()
    return w
end

-- Cancel a want of mine.
function Wanted:Cancel(id)
    local w = self:Get(id)
    if not w or w.who ~= self:MyKey() or not Wanted.IsOpen(w) then return false end
    return self:Update(w, { st = "cancelled" }) ~= nil
end

----------------------------------------------------------------------
-- What arrives: the author's own client counts it
----------------------------------------------------------------------
local state = { base = {}, armed = false, bankOpen = false, gbankOpen = false }
Wanted.state = state

-- My open wants' items: { [item] = want }.
function Wanted:MyOpenItems()
    local me, t, out = self:MyKey(), now(), {}
    for _, w in pairs(store()) do
        if w.who == me and Wanted.IsOpen(w, t) then out[w.item] = w end
    end
    return out
end

-- What an item counts, bags and bank together: moving between the two is not an arrival.
local function countOf(item)
    return tonumber(Compat.GetItemCount(item, true)) or 0
end

-- Start counting an item from what I have now.
function Wanted:Rebase(item)
    if item then state.base[item] = countOf(item) end
end

-- Who brought what just arrived: the sender of a mail opened a moment ago, the partner of a trade just done
-- (when they put that item in), the guild bank while it is open, else myself.
function Wanted:SourceOf(item)
    local t = GetTime and GetTime() or 0
    if state.gbankOpen then return self.BANK end
    local tr = state.trade
    if tr and t - (tr.at or 0) <= self.SOURCE_WINDOW and tr.partner and tr.items and tr.items[item] then
        return tr.partner
    end
    local m = state.mail
    if m and t - (m.at or 0) <= self.SOURCE_WINDOW and m.from then return m.from end
    return self.SELF
end

-- The bags changed: each item of my open wants that grew is credited to whoever brought it. Nothing counts
-- before the login settles nor while my own bank is open (its contents arrive late): those only rebase.
function Wanted:CheckBags()
    local mine = self:MyOpenItems()
    for item, w in pairs(mine) do
        local c = countOf(item)
        local b = state.base[item]
        if b == nil or not state.armed or state.bankOpen then
            state.base[item] = c
        elseif c > b then
            state.base[item] = c
            self:Receive(w, c - b, self:SourceOf(item))
        else
            state.base[item] = c
        end
    end
end

-- `gained` of a want's item arrived from `src`: the want goes down by it, and is filled at zero.
function Wanted:Receive(w, gained, src)
    local take = math.min(gained, Wanted.Left(w))
    if take <= 0 then return end
    local by = {}
    for k, v in pairs(w.by or {}) do by[k] = v end
    by[src] = math.min(self.MAX_N, (by[src] or 0) + take)
    local got = w.got + take
    local st = got >= w.n and "done" or "open"
    self:Update(w, { got = got, by = by, st = st })
    if src ~= self.SELF and src ~= self.BANK then
        GuildOS:Print(string.format(L["%s sent you %s x%d for your want (%d of %d)."], Wanted.NameOf(src), itemText(w.item), take, got, w.n))
    end
    if st == "done" then
        GuildOS:Print(string.format(L["Your want for %s is filled."], itemText(w.item)))
    end
end

----------------------------------------------------------------------
-- Sending: the mail and the trade
----------------------------------------------------------------------
-- Put `need` of an item from my bags into the free `slots`, through `drop(slot)`: whole stacks first, a split
-- for the last. Returns how many went in.
function Wanted:PutItem(item, need, slots, drop)
    if Compat.CursorHasItem() then Compat.ClearCursor() end
    local left, nextSlot = need, 1
    for _, bag in ipairs(Compat.BagIDs()) do
        for slot = 1, Compat.GetContainerNumSlots(bag) do
            if left <= 0 or not slots[nextSlot] then break end
            local info = Compat.GetContainerItemInfo(bag, slot)
            if info and info.itemID == item and not info.isLocked then
                local count = tonumber(info.stackCount) or 1
                if count <= left then
                    Compat.PickupContainerItem(bag, slot)
                    left = left - count
                else
                    Compat.SplitContainerItem(bag, slot, left)
                    left = 0
                end
                drop(slots[nextSlot])
                if Compat.CursorHasItem() then Compat.ClearCursor() end
                nextSlot = nextSlot + 1
            end
        end
        if left <= 0 or not slots[nextSlot] then break end
    end
    return need - left
end

-- How many I would send to a want now: what is still wanted less what is on the way, no more than I carry.
function Wanted:ToSend(w)
    local want = Wanted.Left(w) - Wanted.OnTheWay(w)
    if want <= 0 then want = Wanted.Left(w) end
    return math.max(0, math.min(want, self:Carried(w.item)))
end

-- Send to a want: into the mail being written when the mailbox is open, into the trade when one is open with
-- its author, else open a trade with them where the game can. Returns what happened: "mail", "trade",
-- "opened" or nil and why.
function Wanted:Send(id)
    local w = self:Get(id)
    if not w or not Wanted.IsOpen(w) or w.who == self:MyKey() then return nil, L["That want is no longer open."] end
    local barred = GuildOS.SelfFound and GuildOS.SelfFound:Bar(w.who)
    if barred then return nil, barred end
    local n = self:ToSend(w)
    if n <= 0 then return nil, string.format(L["You carry no %s."], itemText(w.item)) end
    local to = Wanted.NameOf(w.who)
    if state.mailOpen then
        Compat.ShowSendMail()
        local subject = string.format(L["Wanted: %s"], itemName(w.item) or ("item:" .. w.item))
        Compat.FillSendMail(to, subject, 0)
        local put = self:PutItem(w.item, n, Compat.MailFreeSlots(), Compat.ClickSendMailItemButton)
        if put <= 0 then return nil, L["No free attachment slot left in this mail."] end
        state.mailPending = { id = w.id, n = put, to = to, subject = subject }
        state.lastSend = nil
        return "mail", put
    end
    local tr = state.trade
    if tr and tr.open and tr.partner == w.who then
        local put = self:PutItem(w.item, n, Compat.TradeFreeSlots(), Compat.ClickTradeButton)
        if put <= 0 then return nil, L["No free slot left in this trade."] end
        return "trade", put
    end
    if Compat.InitiateTrade(to) then return "opened" end
    return nil, string.format(L["Open your mailbox, or a trade with %s, then click Send again."], to)
end

-- The game is sending a mail (hooked SendMail): to whom and under what subject.
function Wanted:OnSendMail(to, subject)
    state.lastSend = { to = type(to) == "string" and to or "", subject = type(subject) == "string" and subject or "" }
end

-- Only the mail the screen wrote is announced: the same recipient and subject.
function Wanted:OnMailSent()
    local p, sent = state.mailPending, state.lastSend
    state.lastSend = nil
    if not p then return end
    local subj = sent and sent.subject or ""
    local sameSubject = subj ~= "" and (p.subject:sub(1, #subj) == subj or subj:sub(1, #p.subject) == p.subject)
    if not sent or sent.to:lower() ~= p.to:lower() or not sameSubject then return end
    state.mailPending = nil
    local data = { id = p.id, n = p.n, at = now() }
    if self:Apply("sent", data, self:MyKey()) then
        publish("sent", data)
        self:Refresh()
    end
end

-- A mail's item or money was taken: its sender names what arrives in the next few seconds.
-- The inbox shows the roster's spelling of a guildmate ("Ana Costa" on WoW: Forever), never an addon message's.
function Wanted:OnMailTake(mailFrom)
    state.mail = { from = mailFrom and keyOf(mailFrom) or nil, at = GetTime and GetTime() or 0 }
end

function Wanted:OnTradeShow()
    local name, realm = Compat.TradePartner()
    state.trade = { open = true, partner = name and GuildOS:GetPlayerKey(name, realm), items = {} }
end

-- What the other side put in the trade, by item id.
function Wanted:SnapshotTrade()
    local tr = state.trade
    if not (tr and tr.open) then return end
    tr.items = {}
    for _, l in ipairs(Compat.TradeTargetItemLinks()) do
        local id = tonumber(l:match("item:(%d+)"))
        if id then tr.items[id] = true end
    end
end

function Wanted:OnTradeDone()
    local tr = state.trade
    if tr then tr.open, tr.at = false, GetTime and GetTime() or 0 end
end

----------------------------------------------------------------------
-- Sync
----------------------------------------------------------------------
-- What a change from a guildmate means to me, said once in the chat.
function Wanted:Notify(act, w, by)
    if by == self:MyKey() then return end
    if act == "new" then
        local have = self:Carried(w.item)
        if have > 0 then
            GuildOS:Print(string.format(L["%s wants %s x%d, and you carry %d. See Workshop > Wanted."],
                Wanted.NameOf(by), itemText(w.item), w.n, have))
        end
    elseif act == "sent" and w.who == self:MyKey() then
        local x = w.way and w.way[by]
        GuildOS:Print(string.format(L["%s mailed you %s x%d for your want."], Wanted.NameOf(by), itemText(w.item), x and x.n or 0))
    end
end

function Wanted:OnEnvelope(env, from)
    local by = GuildOS:SenderKey(from)   -- Forever's "Ana-Costa" is the roster's "Ana Costa" (#482)
    local data = env and env.data
    if not by or by == self:MyKey() or type(data) ~= "table" then return end
    if env.act == "ask" then
        self:OnAsk()
    elseif env.act == "have" then
        self:Merge(data.l, by)
    else
        local w = self:Apply(env.act, data, by)
        if w then
            self:Notify(env.act, w, by)
            self:Refresh()
        end
    end
end

-- My open wants and the ones closed lately, newest first, for an answer: only I speak for them.
function Wanted:MyList()
    local me, list = self:MyKey(), {}
    for _, w in pairs(store()) do
        if w.who == me then list[#list + 1] = w end
    end
    table.sort(list, function(a, b) return (a.at or 0) > (b.at or 0) end)
    for i = #list, self.HAVE_MAX + 1, -1 do list[i] = nil end
    local out = {}
    for i, w in ipairs(list) do
        out[i] = { id = w.id, item = w.item, n = w.n, got = w.got, note = w.note, st = w.st, by = w.by, ts = w.ts, at = w.at }
    end
    return out
end

-- Wants from an answer by `by`: each counts only when `by` is its author. A newer one replaces what I hold;
-- the "on the way" I know is kept. Mine are never touched. Returns whether it changed.
function Wanted:Merge(list, by)
    if type(list) ~= "table" or not by or by == self:MyKey() then return false end
    local wants, t, changed = store(), now(), false
    for i = 1, math.min(#list, self.HAVE_MAX) do
        local w = clean(list[i], by)
        if w then
            local mine = wants[w.id]
            if not mine then
                local live = Wanted.IsOpen(w, t)
                if (live and openCount(by, t) < self.OPEN_PER and not self:OpenFor(by, w.item))
                    or (not live and t - (w.at or 0) < self.KEEP_DAYS * 86400) then
                    wants[w.id] = w
                    changed = true
                end
            elseif mine.who == by and (w.at or 0) > (mine.at or 0) then
                w.way = (w.st == "open") and (mine.way or {}) or {}
                for k, c in pairs(w.by) do
                    local x = w.way[k]
                    if x and c > ((mine.by or {})[k] or 0) and (x.at or 0) <= w.at then w.way[k] = nil end
                end
                wants[w.id] = w
                changed = true
            end
        end
    end
    if changed then
        self:Prune()
        self:Refresh()
    end
    return changed
end

-- A guildmate logged in and asked: I answer for my own wants, after a random wait, at most once every
-- ANSWER_EVERY.
function Wanted:OnAsk()
    if self.answerPending then return end
    if now() - (self.answeredAt or 0) < self.ANSWER_EVERY then return end
    if #self:MyList() == 0 then return end
    self.answerPending = true
    Compat.After(math.random(2, 10), function()
        self.answerPending = false
        local list = self:MyList()
        if #list == 0 then return end
        self.answeredAt = now()
        publish("have", { l = list })
    end)
end

----------------------------------------------------------------------
-- The item tooltip: who wants it
----------------------------------------------------------------------
local function addTooltipLines(tt)
    if GuildOS.ShowsItemTooltipInfo and not GuildOS:ShowsItemTooltipInfo(tt) then return end
    local _, link = Compat.TooltipItem(tt)
    local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
    if not id then return end
    local list = Wanted:WantersOf(id)
    if #list == 0 then return end
    local parts = {}
    for i, x in ipairs(list) do
        if i > 4 then parts[#parts + 1] = string.format(L["+%d more"], #list - 4); break end
        parts[#parts + 1] = string.format("%s %d", Wanted.NameOf(x.who), x.left)
    end
    local C = GuildOS.Colors
    tt:AddDoubleLine(L["Wanted"], table.concat(parts, " · "), C.gold.r, C.gold.g, C.gold.b, C.text.r, C.text.g, C.text.b)
    tt:Show()
end
Wanted.AddTooltipLines = addTooltipLines

function Wanted:HookTooltips()
    if self.tooltipHooked then return end
    self.tooltipHooked = true
    local function hook(tt) GuildOS:SafeCall(addTooltipLines, tt) end
    Compat.HookTooltip(GameTooltip, "OnTooltipSetItem", hook)
    Compat.HookTooltip(ItemRefTooltip, "OnTooltipSetItem", hook)
end

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------
function Wanted:OnEvent(event, a, b)
    if event == "BAG_UPDATE_DELAYED" then
        GuildOS:Coalesce("wanted.bags", 0.5, function() Wanted:CheckBags() end)
    elseif event == "BANKFRAME_OPENED" then
        state.bankOpen = true
    elseif event == "BANKFRAME_CLOSED" then
        state.bankOpen = false
        GuildOS:Coalesce("wanted.bags", 0.5, function() Wanted:CheckBags() end)
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" or event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        local on = event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW"
        if Compat.IsBankerInteraction(a) then
            state.bankOpen = on
        elseif Compat.IsGuildBankerInteraction(a) then
            state.gbankOpen = on
        end
    elseif event == "GUILDBANKFRAME_OPENED" then
        state.gbankOpen = true
    elseif event == "GUILDBANKFRAME_CLOSED" then
        state.gbankOpen = false
    elseif event == "TRADE_SHOW" then
        self:OnTradeShow()
    elseif event == "TRADE_CLOSED" then
        if state.trade and state.trade.open then state.trade.open = false end
    elseif event == "TRADE_TARGET_ITEM_CHANGED" or event == "TRADE_ACCEPT_UPDATE" then
        self:SnapshotTrade()
    elseif event == "UI_INFO_MESSAGE" then
        if Compat.IsTradeComplete(a, b) then self:OnTradeDone() end
    elseif event == "MAIL_SHOW" then
        state.mailOpen = true
    elseif event == "MAIL_CLOSED" then
        state.mailOpen, state.mailPending = false, nil
    elseif event == "MAIL_SEND_SUCCESS" then
        self:OnMailSent()
    elseif event == "MAIL_FAILED" then
        state.mailPending = nil
    end
    if self.uiEvent then GuildOS:SafeCall(self.uiEvent, event) end
end

function Wanted:Initialize()
    store()
    self:Prune()
    if GuildOS.SyncService then
        GuildOS.SyncService:On(DOMAIN, function(env, from) Wanted:OnEnvelope(env, from) end)
    end
    local f = CreateFrame("Frame")
    self.frame = f
    for _, ev in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
                          "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED",
                          "TRADE_SHOW", "TRADE_CLOSED", "TRADE_TARGET_ITEM_CHANGED", "TRADE_ACCEPT_UPDATE", "UI_INFO_MESSAGE",
                          "MAIL_SHOW", "MAIL_CLOSED", "MAIL_SEND_SUCCESS", "MAIL_FAILED" }) do
        Compat.RegisterEvent(f, ev, true)
    end
    Compat.RegisterBankEvents(f)
    f:SetScript("OnEvent", function(_, event, a, b) GuildOS:SafeCall(Wanted.OnEvent, Wanted, event, a, b) end)
    Compat.HookSendMail(function(to, subject) Wanted:OnSendMail(to, subject) end)
    Compat.HookMailTake(function(mailFrom) Wanted:OnMailTake(mailFrom) end)
    self:HookTooltips()
    -- What I hold when the login settles is the start: nothing before it counts as arrived.
    Compat.After(self.ARM_DELAY, function()
        for item in pairs(Wanted:MyOpenItems()) do Wanted:Rebase(item) end
        state.armed = true
    end)
    Compat.After(math.random(8, 20), function() publish("ask", {}) end)
    Compat.After(30, function() Wanted:Refresh() end)
end
