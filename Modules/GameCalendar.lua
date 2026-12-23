----------------------------------------------------------------------
-- Guild OS - the game's own calendar (guildos-web specs/075, guildos#263)
-- A raid planned on the site, put in WoW: Forever's calendar by an officer's click, and the state the
-- addon's calendar shows for it. This half is the reasoning, with no state and no game calls: the
-- event a raid becomes, which game event is the raid's, and whether the site still has the raid.
-- The calls themselves are in Core/Compat.lua; the clicks, further down.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local GameCalendar = {}
GuildOS.GameCalendar = GameCalendar
local L = GuildOS.L

GameCalendar.TITLE_MAX = 31          -- letters the game's title box takes (Blizzard_Calendar.xml)
GameCalendar.DESC_MAX = 255          -- letters its description takes
-- What the companion's inbox holds, from apps/web/app/api/roster/route.ts in guildos-web: at most ten
-- raids, four weeks ahead, kept three hours after their start. A raid missing from it is only known
-- to be gone inside all three.
GameCalendar.INBOX_CAP = 10
GameCalendar.WINDOW_DAYS = 28
GameCalendar.GRACE = 3 * 3600

local MARK = "guildos:"
-- The raid's short address on the site, printed in the game event (guildos-web#959); the id follows.
GameCalendar.SHORT_URL = "guildos.me/r/"
-- What an event put in the calendar before guildos-web#959 said, in every language the addon speaks: an update
-- replaces it with the line of now, and never touches a description people wrote themselves.
local OLD_LINE = "Sign up in Discord or on guildos.me: answers here do not count yet."
local WEB_PREFIX = "web:"
local UTF8_CHAR = "[%z\1-\127\194-\244][\128-\191]*"

-- The first `n` letters of `s`, never cutting through a multi-byte one.
local function firstLetters(s, n)
    local out, count = {}, 0
    for ch in s:gmatch(UTF8_CHAR) do
        if count >= n then break end
        out[#out + 1] = ch
        count = count + 1
    end
    return table.concat(out), count
end

local function letters(s)
    local _, n = s:gsub(UTF8_CHAR, "")
    return n
end

--- The mark a game event carries in its description to say which site raid it is.
function GameCalendar.Marker(raidId) return MARK .. raidId end

--- The site raid a description names, or nil.
function GameCalendar.RaidIdIn(description)
    if type(description) ~= "string" then return nil end
    return description:match(MARK .. "([%w_%-]+)")
end

--- Whether a game event's description is still the line the addon wrote before guildos-web#959 (in the
--- player's language or in English) plus the mark, and nothing else: then an update may write today's line.
function GameCalendar.IsOldText(description)
    if type(description) ~= "string" then return false end
    local text = description:gsub("%s*" .. MARK .. "[%w_%-]+%s*$", "")
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return false end
    for _, old in ipairs({ OLD_LINE, L[OLD_LINE] }) do
        if text == old or (#text >= 20 and old:sub(1, #text) == text) then return true end
    end
    return false
end

--- The site's id of a raid in the addon's calendar (`web:<id>`), or nil for any other event.
function GameCalendar.RaidIdOf(webEvent)
    local id = type(webEvent) == "table" and webEvent.id
    if type(id) ~= "string" or id:sub(1, #WEB_PREFIX) ~= WEB_PREFIX then return nil end
    return id:sub(#WEB_PREFIX + 1)
end

--- The game event a site raid becomes: { title, description, startsAt }.
function GameCalendar.SpecFor(webEvent)
    local title = firstLetters(tostring(webEvent.title or ""), GameCalendar.TITLE_MAX)
    local raidId = GameCalendar.RaidIdOf(webEvent) or ""
    local mark = GameCalendar.Marker(raidId)
    -- The line people read may be cut; the mark at the end never is.
    local room = GameCalendar.DESC_MAX - letters(mark) - 1
    -- Answers here count since guildos-web#959, for a character linked on the site; the raid's short address
    -- (guildos.me/r/<id>) is where the rest sign up, and the page tells whoever is not linked how to link.
    local text = firstLetters(L["Sign up here, in Discord or at %s (link your character on the site first)."]:format(GameCalendar.SHORT_URL .. raidId), math.max(room, 0))
    -- The raid's clock as it was created goes in as its numbers (guildos-web #411); its instant is then
    -- what the game holds for those numbers on the realm's calendar, which is what matching compares.
    local clock = type(webEvent.clock) == "table" and webEvent.clock or nil
    local startsAt = clock and GuildOS.Compat.EpochOfRealm(clock) or tonumber(webEvent.when) or 0
    return { title = title, description = text .. "\n" .. mark, startsAt = startsAt, clock = clock }
end

-- An hour either way of what an event was put there as is still that event: the realm's clock moving
-- for summer time puts it an hour off, and then it reads out of date and an update fixes it, rather
-- than reading absent and inviting a second one. The hour put on a date past such a change follows
-- today's offset (known limit: the realm's summer-time rule is not modelled).
local SAME_EVENT_TOLERANCE = 3600

--- The game event that is this raid's, among `nativeEvents` ({ title, startsAt, ... }), or nil. First
--- what it was put there as (`webEvent.game`), exactly, then within an hour; then the event the raid
--- would become now, so an identity this client has out of date still finds the event another officer
--- updated. Title and hour together: two raids of one name on one day are two events.
function GameCalendar.Match(webEvent, nativeEvents)
    local list = nativeEvents or {}
    local game = type(webEvent.game) == "table" and webEvent.game or nil
    local gameAt = game and tonumber(game.at)
    if game and type(game.title) == "string" and gameAt then
        for _, e in ipairs(list) do
            if e.title == game.title and e.startsAt == gameAt then return e end
        end
        for _, e in ipairs(list) do
            if e.title == game.title and math.abs(e.startsAt - gameAt) <= SAME_EVENT_TOLERANCE then return e end
        end
    end
    local spec = GameCalendar.SpecFor(webEvent)
    for _, e in ipairs(list) do
        if e.title == spec.title and e.startsAt == spec.startsAt then return e end
    end
    return nil
end

--- Why a day may hold a site raid the game has not been sent yet (#416), or nil: "window" when part of
--- the day is past the inbox's four weeks from `now`, "cap" when the inbox is full (`inbox` as
--- CompanionImport:InboxInfo gives it, with `last`, its latest raid) and the day ends after its last
--- raid. A raid planned two months ahead is on Discord the day it is made and reaches the game only
--- once it is four weeks away; an empty day there says so rather than reading as "nothing planned".
function GameCalendar.NotSentYet(dayEnd, now, inbox)
    dayEnd, now = tonumber(dayEnd) or 0, tonumber(now) or 0
    if dayEnd > now + GameCalendar.WINDOW_DAYS * 86400 then return "window" end
    local last = type(inbox) == "table" and tonumber(inbox.last)
    if last and (tonumber(inbox.count) or 0) >= GameCalendar.INBOX_CAP and dayEnd > last then return "cap" end
    return nil
end

--- Whether an event from the site that is not a raid (guildos-web #652) is gone from it: the inbox's list of
--- events (`info` as CompanionImport:SiteEventsInfo gives it: { ids, count, at, last }) leaves it out, and the
--- inbox could tell. The same reasoning as "gone" in StateOf and the window of NotSentYet (#416): only inside
--- the inbox's window from when it was written, never past three hours after its start, below the inbox's cap
--- (or, at the cap, no later than its last event), and never from an inbox older than the one that brought the
--- event (`signupsAt`): one that only left the window is not called cancelled, and comes back when it returns.
function GameCalendar.SiteEventGone(webEvent, info, now)
    local at = type(info) == "table" and type(info.ids) == "table" and tonumber(info.at)
    local raidId = GameCalendar.RaidIdOf(webEvent)
    if not (at and raidId) or info.ids[raidId] then return false end
    local known = tonumber(webEvent.signupsAt) or 0
    if known <= 0 or known > at then return false end
    local when = tonumber(webEvent.when) or 0
    now = tonumber(now) or GetServerTime()
    if when < at - GameCalendar.GRACE or when > at + GameCalendar.WINDOW_DAYS * 86400 or when < now - GameCalendar.GRACE then
        return false
    end
    local last = tonumber(info.last)
    if (tonumber(info.count) or 0) >= GameCalendar.INBOX_CAP and (not last or when > last) then return false end
    return true
end

--- What the addon's calendar says about a site raid and the game's calendar:
---   "gone"    the site no longer sends it (inferred, and only where the inbox can tell);
---   "absent"  not in the game's calendar;
---   "stale"   in it, but the site has since changed its title or hour;
---   "present" in it, as the site has it.
--- `inbox` is { ids, count, at }, or nil. Gone needs an inbox at least as new as what this client
--- knows of the raid (`signupsAt`, the site's answer it came with): a raid another officer's newer
--- inbox brought in is not gone from this one's older one. The window is the inbox's, from when it
--- was written, and a raid three hours past its start is past, never gone.
function GameCalendar.StateOf(webEvent, nativeEvents, inbox)
    local at = type(inbox) == "table" and type(inbox.ids) == "table" and tonumber(inbox.at)
    if at then
        local raidId = GameCalendar.RaidIdOf(webEvent)
        local known = tonumber(webEvent.signupsAt) or 0
        local when, now = tonumber(webEvent.when) or 0, GetServerTime()
        local inWindow = when >= at - GameCalendar.GRACE and when <= at + GameCalendar.WINDOW_DAYS * 86400
            and when >= now - GameCalendar.GRACE
        if raidId and not inbox.ids[raidId] and (tonumber(inbox.count) or 0) < GameCalendar.INBOX_CAP
            and known > 0 and known <= at and inWindow then
            return "gone"
        end
    end
    local native = GameCalendar.Match(webEvent, nativeEvents)
    if not native then return "absent" end
    local spec = GameCalendar.SpecFor(webEvent)
    if native.title ~= spec.title or native.startsAt ~= spec.startsAt then return "stale" end
    return "present"
end

----------------------------------------------------------------------
-- The clicks. Only an officer's, only on WoW: Forever, and only from a button: the game refuses
-- creating and editing to anything else. The game answers later (a new event or a refreshed list, or
-- CALENDAR_UPDATE_ERROR), so each action reports through `done(ok, message)` once; its own return says
-- only whether the click could start it. What the raid was put there as is kept, and shared with the
-- other officers, only once the game shows it.
----------------------------------------------------------------------
local ANSWER_WAIT = 6            -- seconds the game has to answer before the officer is told it did not
local AROUND = 86400             -- the game's events read around a raid, either side of it
local NEAR = 12 * 3600           -- a same-named guild event this close to a raid's hour may be that raid's

local function eventOf(eventId)
    local e = GuildOS.Calendar and GuildOS.Calendar:GetEvents()[eventId]
    return GameCalendar.RaidIdOf(e) and e or nil
end

-- The game's events around a raid: its hour on the site and, if it was put there, the hour it was put
-- at. Nil while the game has not read its calendar: unknown, never empty.
local function nativeAround(e)
    local when = tonumber(e.when) or 0
    local put = type(e.game) == "table" and tonumber(e.game.at) or when
    return GuildOS.Compat.CalendarGuildEvents(math.min(when, put) - AROUND, math.max(when, put) + AROUND)
end

local function has(list, title, at)
    for _, n in ipairs(list) do
        if n.title == title and n.startsAt == at then return true end
    end
    return false
end

-- A guild event of the raid's name near its hour that no other site raid holds: an event moved or
-- retitled by hand in the game, or one whose answer the addon missed. Putting another would double it.
local function sameNameNearby(e, list, spec)
    local held = {}
    for id, other in pairs(GuildOS.Calendar:GetEvents()) do
        if id ~= e.id and GameCalendar.RaidIdOf(other) then
            local m = GameCalendar.Match(other, list)
            if m then held[m] = true end
        end
    end
    for _, n in ipairs(list) do
        if not held[n] and n.title == spec.title and math.abs(n.startsAt - spec.startsAt) <= NEAR then return true end
    end
    return false
end

--- Whether this client may act on the game's calendar at all.
function GameCalendar:CanAct()
    return GuildOS:IsOfficer() and GuildOS.Compat.CalendarAvailable()
end

--- Whether an action on this raid is waiting for the game's answer.
function GameCalendar:IsWaiting(eventId) return self._pending ~= nil and self._pending[eventId] == true end

-- The one frame this module listens with, made on first use: the game's answers, and the open event
-- closing (which ends a half-done update).
function GameCalendar:_Listen()
    if self._frame then return end
    self._frame = CreateFrame("Frame")
    self._frame:RegisterEvent("CALENDAR_NEW_EVENT")
    self._frame:RegisterEvent("CALENDAR_UPDATE_EVENT_LIST")
    self._frame:RegisterEvent("CALENDAR_UPDATE_ERROR")
    self._frame:RegisterEvent("CALENDAR_CLOSE_EVENT")
    self._frame:SetScript("OnEvent", function(_, event, reason) GameCalendar:_OnAnswer(event, reason) end)
end

-- Waits for the game's answer about `eventId`: `shows()` is true once the game shows what was asked. A
-- refusal ends it with the game's own sentence for its reason; silence, with ours. While it waits,
-- nothing else is started on that raid.
function GameCalendar:_Await(eventId, shows, onTaken, done)
    self._waits, self._pending = self._waits or {}, self._pending or {}
    self._pending[eventId] = true
    local wait = {}
    local function finish(ok, msg)
        if wait.over then return end
        wait.over = true
        self._pending[eventId] = nil
        for i, w in ipairs(self._waits) do if w == wait then table.remove(self._waits, i) break end end
        if ok and onTaken then onTaken() end
        if done then done(ok, msg) end
    end
    wait.shows, wait.finish = shows, finish
    self._waits[#self._waits + 1] = wait
    self:_Listen()
    GuildOS.Compat.After(ANSWER_WAIT, function() finish(false, L["The game did not answer. Check its calendar."]) end)
end

function GameCalendar:_OnAnswer(event, reason)
    if event == "CALENDAR_CLOSE_EVENT" then
        self._open = nil
        return
    end
    for _, w in ipairs({ unpack(self._waits or {}) }) do
        if event == "CALENDAR_UPDATE_ERROR" then
            local said = type(reason) == "string" and type(_G[reason]) == "string" and _G[reason] or tostring(reason)
            w.finish(false, said)
        elseif w.shows() then
            w.finish(true)
        end
    end
end

-- The checks every click makes first; nil when it may go on, else false and why.
function GameCalendar:_Refuse(eventId)
    if not self:CanAct() then return false, L["Only an officer can do this, on WoW: Forever."] end
    if self:IsWaiting(eventId) then return false, L["Waiting for the game's answer."] end
    return nil
end


--- Puts a site raid in the game's calendar, as a guild event with sign-up.
function GameCalendar:Put(eventId, done)
    local refused, why = self:_Refuse(eventId)
    if refused == false then return refused, why end
    local e = eventOf(eventId)
    if not e then return false end
    local list = nativeAround(e)
    if not list then return false, L["The game's calendar is still loading. Try again in a moment."] end
    if GameCalendar.Match(e, list) then return false, L["It is already in the game's calendar."] end
    local spec = GameCalendar.SpecFor(e)
    if sameNameNearby(e, list, spec) then
        return false, L["The game's calendar already has a guild event with this name around that time. Update or remove it there first."]
    end
    self._open = nil
    local ok, err = GuildOS.Compat.CalendarCreateGuildEvent(spec)
    if not ok then return false, err end
    self:_Await(eventId, function()
        local now = nativeAround(e)
        return now ~= nil and has(now, spec.title, spec.startsAt)
    end, function() GuildOS.Calendar:SetGameEvent(eventId, { title = spec.title, at = spec.startsAt }) end, done)
    return true
end

--- Whether the last click opened this raid's game event, waiting for the click that saves it.
function GameCalendar:IsOpenFor(eventId) return self._open ~= nil and self._open.id == eventId end

-- Opens the raid's game event for the click that saves it, and remembers which event that was.
function GameCalendar:_Open(eventId, e)
    local list = nativeAround(e)
    if not list then return false, L["The game's calendar is still loading. Try again in a moment."] end
    local native = GameCalendar.Match(e, list)
    if not native then return false, L["It is not in the game's calendar."] end
    local ok, err = GuildOS.Compat.CalendarOpenEvent(native)
    if not ok then return false, err end
    self:_Listen()
    self._open = { id = eventId, title = native.title, at = native.startsAt }
    return "opened"
end

--- Brings the game's event in line with the site, in two clicks: the first opens it (returns "opened"),
--- the second saves the site's title and hour onto it, after checking the event still open is this
--- raid's (another may have been opened meanwhile: then it is opened again and nothing is saved). The
--- description is left as it is in the game, where people may have written in it, unless it is still only the
--- addon's line from before guildos-web#959 (`IsOldText`).
function GameCalendar:Refresh(eventId, done)
    local refused, why = self:_Refuse(eventId)
    if refused == false then return refused, why end
    local e = eventOf(eventId)
    if not e then return false end
    if not self:IsOpenFor(eventId) then return self:_Open(eventId, e) end
    local open = GuildOS.Compat.CalendarOpenedEvent()
    if not open or open.title ~= self._open.title or open.startsAt ~= self._open.at then
        return self:_Open(eventId, e)
    end
    self._open = nil
    local spec = GameCalendar.SpecFor(e)
    -- The old line ("answers here do not count yet") is no longer true: replaced, and only when it is all there is.
    local description = GameCalendar.IsOldText(open.description) and spec.description or nil
    local ok, err = GuildOS.Compat.CalendarApplyEdit({ title = spec.title, startsAt = spec.startsAt, clock = spec.clock, description = description })
    if not ok then return false, err end
    self:_Await(eventId, function()
        local now = nativeAround(e)
        return now ~= nil and has(now, spec.title, spec.startsAt)
    end, function() GuildOS.Calendar:SetGameEvent(eventId, { title = spec.title, at = spec.startsAt }) end, done)
    return true
end

----------------------------------------------------------------------
-- What the addon's calendar shows for a site raid, and what its button does. Decided here, so the
-- panel only draws (Rule 10).
----------------------------------------------------------------------
local STATE_TEXT = {
    present = L["In the game's calendar."],
    stale = L["In the game's calendar, out of date."],
    absent = L["Not in the game's calendar yet."],
    gone = L["No longer on the website."],
}
local DONE_TEXT = {
    put = L["It is in the game's calendar now."],
    refresh = L["The game's calendar is up to date."],
}

--- { text, action, label }: the state line, and for whoever may act the button's action
--- ("put", "refresh") and label. Nothing to do, or an answer from the game still awaited
--- (`waiting`): no action.
function GameCalendar.ViewOf(state, hasNative, canAct, isOpen, waiting)
    if waiting then return { text = L["Waiting for the game's answer..."] } end
    -- The game refuses an addon removing a guild event, from a timer, one click or two (measured on 7/11):
    -- a raid gone from the site but still in the game says how to do it by hand, to whoever reads it.
    if state == "gone" and hasNative then return { text = L["No longer on the website. Delete it by hand in the game's calendar."] } end
    local view = { text = STATE_TEXT[state] }
    if not canAct then return view end
    if state == "absent" then
        view.action, view.label = "put", L["Put in the game's calendar"]
    elseif state == "stale" then
        view.action, view.label = "refresh", isOpen and L["Confirm"] or L["Update in the game's calendar"]
    end
    return view
end

--- The view of one raid, from the game's events and the inbox read once for the whole panel. Events
--- not read yet (nil) say so and offer nothing.
function GameCalendar:ViewFor(webEvent, nativeEvents, inbox)
    if nativeEvents == nil then return { text = L["Reading the game's calendar..."] } end
    local state = GameCalendar.StateOf(webEvent, nativeEvents, inbox)
    local native = GameCalendar.Match(webEvent, nativeEvents)
    return GameCalendar.ViewOf(state, native ~= nil, self:CanAct(), self:IsOpenFor(webEvent.id), self:IsWaiting(webEvent.id))
end

local function redraw()
    if GuildOS.Calendar and GuildOS.Calendar.Refresh then GuildOS.Calendar:Refresh() end
end

-- Drawn again when the game hands its calendar over, so "reading" turns into the state (I5).
if GuildOS.Compat and GuildOS.Compat.OnCalendarUpdate then GuildOS.Compat.OnCalendarUpdate(redraw) end

----------------------------------------------------------------------
-- Birthdays (issue #428): this month's, one guild announcement a click, never on its own. The game
-- takes one new event per click, so the button puts the next one missing and says how many are left.
----------------------------------------------------------------------
local BIRTHDAY_MARK = MARK .. "birthday"

--- The game event a birthday becomes: an announcement at Birthdays.GAME_HOUR (noon) on the realm's
--- calendar that day.
function GameCalendar.BirthdaySpec(b)
    local title = firstLetters(string.format(L["Birthday: %s"], tostring(b.name or "")), GameCalendar.TITLE_MAX)
    local room = GameCalendar.DESC_MAX - letters(BIRTHDAY_MARK) - 1
    local text = firstLetters(L["A birthday shared in GuildOS."], math.max(room, 0))
    local hour = GuildOS.Birthdays and GuildOS.Birthdays.GAME_HOUR or 12
    local clock = { year = b.year, month = b.month, day = b.day, hour = hour, minute = 0 }
    return { title = title, description = text .. "\n" .. BIRTHDAY_MARK, clock = clock,
             startsAt = GuildOS.Compat.EpochOfRealm(clock) }
end

local function birthdayId(spec) return spec.title .. "@" .. tostring(spec.startsAt) end

--- The birthdays of the rest of this month not in the game's calendar yet, as specs; nil while the game
--- has not read its calendar. One the game refused this session is left out: it never holds the rest up.
function GameCalendar:MissingBirthdays(now)
    local B = GuildOS.Birthdays
    if not B then return {} end
    local specs = {}
    for _, b in ipairs(B:RestOfMonth(now)) do specs[#specs + 1] = GameCalendar.BirthdaySpec(b) end
    if #specs == 0 then return specs end
    local list = GuildOS.Compat.CalendarGuildEvents(specs[1].startsAt - AROUND, specs[#specs].startsAt + AROUND)
    if not list then return nil end
    local out = {}
    for _, s in ipairs(specs) do
        if not has(list, s.title, s.startsAt) and not (self._refused or {})[birthdayId(s)] then out[#out + 1] = s end
    end
    return out
end

--- The calendar's button: puts the next birthday of this month in the game's calendar, from a click.
function GameCalendar:PutNextBirthday()
    if not self:CanAct() then return GuildOS:Print(L["Only an officer can do this, on WoW: Forever."]) end
    if self:IsWaiting("birthdays") then return GuildOS:Print(L["Waiting for the game's answer."]) end
    GuildOS.Compat.CalendarRequest()
    local missing = self:MissingBirthdays(GetServerTime())
    if not missing then return GuildOS:Print(L["The game's calendar is still loading. Try again in a moment."]) end
    local spec = missing[1]
    if not spec then return GuildOS:Print(L["Every birthday left this month is in the game's calendar."]) end
    local left = #missing - 1
    local function refused(msg)
        self._refused = self._refused or {}
        self._refused[birthdayId(spec)] = true
        if msg then GuildOS:Print(msg) end
        if left > 0 then GuildOS:Print(string.format(L["%s was left out. Click again for the next (%d left)."], spec.title, left)) end
    end
    local ok, err = GuildOS.Compat.CalendarCreateGuildAnnouncement(spec)
    if not ok then return refused(err) end
    self:_Await("birthdays", function()
        local now = GuildOS.Compat.CalendarGuildEvents(spec.startsAt - AROUND, spec.startsAt + AROUND)
        return now ~= nil and has(now, spec.title, spec.startsAt)
    end, nil, function(done, msg)
        if done then
            GuildOS:Print(left > 0 and string.format(L["%s is in the game's calendar. Click again for the next (%d left)."], spec.title, left)
                or string.format(L["%s is in the game's calendar. That was the last one this month."], spec.title))
        else
            refused(msg)
        end
        redraw()
    end)
end

--- The panel's button: runs the action and says, in the chat window, what came of it.
function GameCalendar:Act(eventId, action)
    local run = ({ put = self.Put, refresh = self.Refresh })[action]
    if not run then return end
    local started, why = run(self, eventId, function(ok, msg)
        if ok then GuildOS:Print(DONE_TEXT[action]) elseif msg then GuildOS:Print(msg) end
        redraw()
    end)
    if started == "opened" then
        GuildOS:Print(L["Opened in the game's calendar: click Confirm to save it."])
    elseif not started and why then
        GuildOS:Print(why)
    end
    redraw()
end
