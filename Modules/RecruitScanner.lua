----------------------------------------------------------------------
-- Guild OS - Recruit Scanner
-- Active recruiting: /who-scan unguilded candidates, mass-whisper a
-- template, capture replies. Officer-gated, OFF by default, fail-safe.
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local RecruitScanner = {}
GuildOS.RecruitScanner = RecruitScanner
local L = GuildOS.L

RecruitScanner.DEFAULTS = {
    template    = "Hi [player], we're recruiting — whisper me if interested!",
    minLevel    = 0,
    maxLevel    = GuildOS.Client.maxLevel,
    classes     = {},     -- set { WARRIOR=true }; empty = any
    batchMax    = 10,
    cooldownSec = 1800,   -- before #686; read by nothing now but an older client's saved variables
    cooldownDays = 30,    -- a player contacted within this many days is not offered again; 0 = never again (#686)
    mode        = "whisper",   -- whisper | both | invite (#474)
    filters     = {},     -- the saved filters, by name (#474)
}

-- The choices the screen offers (#686, #474).
RecruitScanner.COOLDOWN_DAYS = { 1, 3, 7, 14, 30, 90, 0 }
RecruitScanner.MODES = { "whisper", "both", "invite" }
RecruitScanner.TEMPLATE_MAX = 255
RecruitScanner.NAME_MAX = 32       -- bytes of a template's or a filter's name
RecruitScanner.TEMPLATES_MAX = 20
RecruitScanner.FILTERS_MAX = 20
RecruitScanner.REPLY_DAYS = 14     -- a whisper back counts as a reply when this officer contacted them this recently

function RecruitScanner:Initialize()
    GuildOS.db.recruitScanner = GuildOS.db.recruitScanner or {}
    for k, v in pairs(self.DEFAULTS) do
        if GuildOS.db.recruitScanner[k] == nil then
            GuildOS.db.recruitScanner[k] = (type(v) == "table") and GuildOS:DeepCopy(v) or v
        end
    end
    GuildOS.db.recruitScanner.inbox = GuildOS.db.recruitScanner.inbox or {}
    self:_MigrateTemplates(GuildOS.db.recruitScanner)
    self:_ExpireInbox()     -- replies from weeks ago are not applicants waiting (issue #311)
    self._results = {}
    self._contactCd = {}
    self._RegisterEvents = self._RegisterEvents or function() end
    self:_RegisterEvents()      -- real body in Task 2 (until then, a stub below)
    self:_RegisterTests()
end

----------------------------------------------------------------------
-- Pure logic (unit-tested)
----------------------------------------------------------------------
-- The key a contacted player's cooldown and reply are remembered under: the whole key on retail
-- (a name without a realm is this realm's), the name alone elsewhere (issue #184).
local function contactKey(name)
    if GuildOS.Client.isRetail then return GuildOS:KeyOfRosterName(name) end
    return name:match("^([^-]+)") or name
end

-- A template filled for a candidate: {NAME} {GUILD} {CLASS} {LEVEL} (#474, any case), and the older [player]
-- [class] [level]. {CLASS} is the class as the game names it; [class] stays the class's token, as it always was.
function RecruitScanner:_ExpandTemplate(tmpl, cand)
    tmpl = tmpl or ""
    cand = cand or {}
    local guild = (GetGuildInfo and GetGuildInfo("player")) or ""
    local className = (cand.class and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cand.class]) or cand.class or ""
    local fill = { name = cand.name or "", guild = guild, class = className, level = tostring(cand.level or "") }
    local out = tmpl
    out = out:gsub("%[player%]", function() return cand.name or "" end)
    out = out:gsub("%[class%]", function() return cand.class or "" end)
    out = out:gsub("%[level%]", function() return tostring(cand.level or "") end)
    out = out:gsub("{(%a+)}", function(w) return fill[w:lower()] end)
    return out
end

----------------------------------------------------------------------
-- Templates and saved filters (#474)
--
--   cfg.templates = { { id, name, text } }, cfg.templateId: the one in use. The single template before #474 becomes
--   the first, "Default". There is always one.
--   cfg.filters = { [name] = { minLevel, maxLevel, classes, templateId, mode } }, cfg.filterName: the one picked.
----------------------------------------------------------------------
local function cleanName(v, max)
    if type(v) ~= "string" then return nil end
    local s = GuildOS:SanitizeUserText(v, max or RecruitScanner.NAME_MAX)
    s = s and s:match("^%s*(.-)%s*$") or ""
    return s ~= "" and s or nil
end

function RecruitScanner:_MigrateTemplates(cfg)
    if type(cfg.templates) ~= "table" or #cfg.templates == 0 then
        cfg.templates = { { id = 1, name = GuildOS.L["Default"], text = cfg.template or self.DEFAULTS.template } }
    end
    local seen, nextId, kept = {}, 1, {}
    for _, t in ipairs(cfg.templates) do
        local id = type(t) == "table" and tonumber(t.id) or nil
        if id and type(t.text) == "string" and not seen[id] then
            seen[id] = true
            t.id = id
            nextId = math.max(nextId, id + 1)
            t.name = cleanName(t.name) or GuildOS.L["Default"]
            kept[#kept + 1] = t
        end
    end
    cfg.templates = kept
    if #cfg.templates == 0 then
        cfg.templates = { { id = nextId, name = GuildOS.L["Default"], text = self.DEFAULTS.template } }
    end
    if not self:_TemplateById(cfg, cfg.templateId) then cfg.templateId = cfg.templates[1].id end
    if type(cfg.filters) ~= "table" then cfg.filters = {} end
    if cfg.filterName and not cfg.filters[cfg.filterName] then cfg.filterName = nil end
    local known = false
    for _, m in ipairs(self.MODES) do if cfg.mode == m then known = true end end
    if not known then cfg.mode = "whisper" end
    if type(cfg.cooldownDays) ~= "number" or cfg.cooldownDays < 0 then cfg.cooldownDays = self.DEFAULTS.cooldownDays end
end

function RecruitScanner:_TemplateById(cfg, id)
    for _, t in ipairs(cfg.templates or {}) do if t.id == id then return t end end
    return nil
end

local function cfgOf() return GuildOS.db.recruitScanner end

--- The template in use.
function RecruitScanner:CurrentTemplate()
    local cfg = cfgOf()
    if type(cfg.templates) ~= "table" or #cfg.templates == 0 then self:_MigrateTemplates(cfg) end
    return self:_TemplateById(cfg, cfg.templateId) or cfg.templates[1]
end

function RecruitScanner:Templates() return cfgOf().templates or {} end

function RecruitScanner:UseTemplate(id)
    local cfg = cfgOf()
    if not self:_TemplateById(cfg, id) then return false end
    cfg.templateId = id
    cfg.template = self:CurrentTemplate().text   -- what an older client reads
    return true
end

--- The text of the template in use, edited (cut to the game's 255 bytes).
function RecruitScanner:SetTemplateText(text)
    local t = self:CurrentTemplate()
    if type(text) ~= "string" then return false end
    t.text = text:sub(1, self.TEMPLATE_MAX)
    cfgOf().template = t.text
    return true
end

--- A new template, named, with this text (the current one's when none): it becomes the one in use. Its id, or nil.
function RecruitScanner:AddTemplate(name, text)
    local cfg = cfgOf()
    name = cleanName(name)
    if not name or #cfg.templates >= self.TEMPLATES_MAX then return nil end
    local id = 1
    for _, t in ipairs(cfg.templates) do id = math.max(id, t.id + 1) end
    cfg.templates[#cfg.templates + 1] = { id = id, name = name,
        text = (type(text) == "string" and text or self:CurrentTemplate().text):sub(1, self.TEMPLATE_MAX) }
    self:UseTemplate(id)
    return id
end

--- Delete a template; the last one stays. Filters that used it fall back to the first. Whether it went.
function RecruitScanner:DeleteTemplate(id)
    local cfg = cfgOf()
    if #cfg.templates <= 1 then return false end
    for i, t in ipairs(cfg.templates) do
        if t.id == id then
            table.remove(cfg.templates, i)
            if cfg.templateId == id then self:UseTemplate(cfg.templates[1].id) end
            for _, f in pairs(cfg.filters) do
                if f.templateId == id then f.templateId = cfg.templates[1].id end
            end
            return true
        end
    end
    return false
end

local function copySet(t)
    local out = {}
    for k, v in pairs(type(t) == "table" and t or {}) do if v then out[k] = true end end
    return out
end

--- Save the scanner's settings now (levels, classes, template, mode) as a named filter; the same name overwrites.
function RecruitScanner:SaveFilter(name)
    local cfg = cfgOf()
    name = cleanName(name)
    if not name then return false end
    local count = 0
    for _ in pairs(cfg.filters) do count = count + 1 end
    if not cfg.filters[name] and count >= self.FILTERS_MAX then return false end
    cfg.filters[name] = { minLevel = cfg.minLevel, maxLevel = cfg.maxLevel, classes = copySet(cfg.classes),
                          templateId = cfg.templateId, mode = cfg.mode }
    cfg.filterName = name
    return true
end

--- Pick a saved filter: its settings become the scanner's. Whether it was found.
function RecruitScanner:ApplyFilter(name)
    local cfg = cfgOf()
    local f = name and cfg.filters[name]
    if type(f) ~= "table" then
        cfg.filterName = nil
        return false
    end
    local cap = GuildOS.Client.maxLevel
    cfg.minLevel = math.max(0, math.min(cap, tonumber(f.minLevel) or 0))
    cfg.maxLevel = math.max(0, math.min(cap, tonumber(f.maxLevel) or cap))
    cfg.classes = copySet(f.classes)
    if self:_TemplateById(cfg, f.templateId) then self:UseTemplate(f.templateId) end
    for _, m in ipairs(self.MODES) do if f.mode == m then cfg.mode = m end end
    cfg.filterName = name
    self:FiltersChanged()
    return true
end

function RecruitScanner:DeleteFilter(name)
    local cfg = cfgOf()
    if not (name and cfg.filters[name]) then return false end
    cfg.filters[name] = nil
    if cfg.filterName == name then cfg.filterName = nil end
    return true
end

--- The saved filters' names, sorted.
function RecruitScanner:FilterNames()
    local out = {}
    for n in pairs(cfgOf().filters or {}) do out[#out + 1] = n end
    table.sort(out, function(a, b) return a:lower() < b:lower() end)
    return out
end

----------------------------------------------------------------------
-- Who was contacted (#686): RecruitContacts keeps it for good and shares it among officers; `_contactCd` is this
-- session's copy (and all there is where that module is not loaded).
----------------------------------------------------------------------
local function cooldownSeconds()
    local days = tonumber((GuildOS.db.recruitScanner or {}).cooldownDays) or 30
    return days > 0 and days * 86400 or 100 * 365 * 86400
end

--- Whether the player is on the do-not-whisper list.
function RecruitScanner:Blocked(name)
    local RC = GuildOS.RecruitContacts
    return RC ~= nil and RC:IsBlocked(name)
end

--- Whether the player was contacted within the cooldown, by this session or by any officer.
function RecruitScanner:Contacted(name)
    local cd = self._contactCd and self._contactCd[contactKey(name)]
    if cd and cd > GetServerTime() then return true end
    local RC = GuildOS.RecruitContacts
    return RC ~= nil and RC:Recent(name, (GuildOS.db.recruitScanner or {}).cooldownDays)
end

-- The player was contacted now: this session's copy, and RecruitContacts for good.
function RecruitScanner:_Remember(names)
    local until_ = GetServerTime() + cooldownSeconds()
    for _, n in ipairs(names) do self._contactCd[contactKey(n)] = until_ end
    local RC = GuildOS.RecruitContacts
    if RC then RC:Record(names) end
end

--- The scan's results as the screen shows them: `fresh` (never contacted, or the cooldown has passed) and
--- `contacted` (within it); players on the do-not-whisper list in neither.
function RecruitScanner:Split(results)
    local fresh, contacted = {}, {}
    for _, cand in ipairs(results or self:GetResults()) do
        local who = self:Addr(cand)
        if not self:Blocked(who) then
            if self:Contacted(who) then contacted[#contacted + 1] = cand else fresh[#fresh + 1] = cand end
        end
    end
    return fresh, contacted
end

-- Who a candidate is to the scanner: the name it is selected, shown and whispered by. On retail
-- /who names a connected realm's player with their realm, and two namesakes differ only by it, so
-- it is the whole name /who gave; elsewhere the name alone, as before (issue #184).
function RecruitScanner:Addr(cand)
    return GuildOS.Client.isRetail and cand.full or cand.name
end

function RecruitScanner:_CandidateOK(cand, filters, isBannedFn)
    if not cand or not cand.name then return false end
    if cand.guilded then return false end                       -- unguilded only
    filters = filters or {}
    if (filters.minLevel or 0) > 0 and (cand.level or 0) < filters.minLevel then return false end
    if filters.maxLevel and (cand.level or 0) > filters.maxLevel then return false end
    if filters.classes and next(filters.classes) ~= nil and not filters.classes[cand.class] then return false end
    if isBannedFn and isBannedFn(cand.full or cand.name) then return false end   -- /who's realm too (#184)
    return true
end

----------------------------------------------------------------------
-- /who sweep (fail-safe, #467)
--
-- One /who answers about 50 players, so one query for the whole level range missed most of a busy realm. The scan
-- is a sweep of slices instead, as Ultimate Guild Invite does: the first is the whole range, as before; when the
-- server cut it short (full), the level seeds follow, every one asked once, and a full slice under a seed is split
-- deepest first, by level, then class, then race, then the zones earlier answers named; one still full at the end
-- is truncated. Each /who needs a click (C_FriendList.SendWho is a hardware event on every client), so Scan sends
-- the first slice and the button then reads "Next slice (k/N)"; no timer ever sends one. The server's "You are
-- doing that too fast" is never risked: one /who out at a time (the recruitment's own check waits for it), the next
-- only after an answer or the timeout and at least `gap` after the last /who anyone sent, and ERR_GENERIC_THROTTLE
-- doubles the gap and asks the same slice again. On WoW: Forever the quiet window (Compat.SetWhoToUI) is open only
-- while a /who is out. Closing the panel pauses the sweep; Scan again (New scan) or a changed filter starts over.
----------------------------------------------------------------------
RecruitScanner.SWEEP = {
    gap             = 6,     -- seconds between two /who
    maxGap          = 30,    -- the gap doubles on the server's "too fast", up to this; halves back on each answer
    timeout         = 6,     -- a /who unanswered this long is given up
    fullAt          = 49,    -- an answer this long is the server's cut, not everyone
    maxQueries      = 60,    -- the sweep stops at this many /who,
    maxSeconds      = 600,   -- or after this long on screen,
    targetUnguilded = 200,   -- or once it has this many candidates
}

local function clock() return (GetTime and GetTime()) or 0 end

-- The seed bands for a level range on a game capped at `cap`, the top first: the decades 1-9, 10-19, ... up to the
-- cap's own, which is cut finer (for 60: 50-54, 55-58, 59, 60), each clipped to the scanner's min and max levels.
function RecruitScanner:_SeedSlices(lo, hi, cap, class)
    cap = cap or GuildOS.Client.maxLevel
    lo = math.max(1, lo or 1)
    hi = math.min(cap, hi or cap)
    local top = math.max(10, math.floor((cap - 1) / 10) * 10)
    local bands = { { 1, 9 } }
    for s = 10, top - 10, 10 do bands[#bands + 1] = { s, s + 9 } end
    for _, b in ipairs({ { top, top + 4 }, { top + 5, cap - 2 }, { cap - 1, cap - 1 }, { cap, cap } }) do
        local last = bands[#bands]
        local a = math.max(b[1], last[2] + 1)
        if a <= b[2] then bands[#bands + 1] = { a, b[2] } end
    end
    local out = {}
    for i = #bands, 1, -1 do
        local a, b = math.max(lo, bands[i][1]), math.min(hi, bands[i][2])
        if a <= b then out[#out + 1] = { lmin = a, lmax = b, class = class, seed = true } end
    end
    return out
end

-- Whether an answer was cut short by the server: about 50 back, or fewer than matched.
function RecruitScanner:_SliceFull(n, total)
    n = tonumber(n) or 0
    return n >= self.SWEEP.fullAt or (tonumber(total) or 0) > n
end

local function sliceChild(slice, k, v)
    local c = { lmin = slice.lmin, lmax = slice.lmax, class = slice.class, race = slice.race, zone = slice.zone }
    if k then c[k] = v end
    return c
end

-- A full slice's children, to be asked in order: the whole range's seeds; else its level range halved, down to a
-- level; then by class (ctx.classes), then race (ctx.races), then zone (ctx.zones, seen in earlier answers). nil
-- when nothing is left to split it by: the slice is truncated.
function RecruitScanner:_SplitSlice(slice, ctx)
    ctx = ctx or {}
    if slice.root then
        local seeds = self:_SeedSlices(slice.lmin, slice.lmax, ctx.cap, slice.class)
        if #seeds > 1 then return seeds end
    end
    if slice.lmax > slice.lmin then
        local mid = math.floor((slice.lmin + slice.lmax) / 2)
        local a, b = sliceChild(slice), sliceChild(slice)
        a.lmin, a.lmax, b.lmin, b.lmax = mid + 1, slice.lmax, slice.lmin, mid   -- the higher half first
        return { a, b }
    end
    for _, step in ipairs({ { "class", ctx.classes }, { "race", ctx.races }, { "zone", ctx.zones } }) do
        local key, list = step[1], step[2]
        if not slice[key] then
            local out = {}
            for _, v in ipairs(list or {}) do out[#out + 1] = sliceChild(slice, key, v) end
            if #out > 0 then return out end
        end
    end
    return nil
end

-- Where a full slice's children go: a seed's and the whole range's at the back, so every seed is asked once before
-- any goes deeper; any other's at the front, so a seed is finished depth first. `queue` is changed in place.
function RecruitScanner:_Enqueue(queue, slice, kids)
    if slice.root or slice.seed then
        for _, k in ipairs(kids) do queue[#queue + 1] = k end
    else
        for i = #kids, 1, -1 do table.insert(queue, 1, kids[i]) end
    end
end

-- Adds an answer's candidates to `into`, once each by contactKey (a player in two slices is one), those the
-- scanner's filters take. Returns how many were new.
function RecruitScanner:_Merge(into, index, cands, filters, isBannedFn)
    local added = 0
    for _, cand in ipairs(cands or {}) do
        local key = cand.name and contactKey(cand.full or cand.name)
        if key and not index[key] and self:_CandidateOK(cand, filters, isBannedFn) then
            index[key] = true
            into[#into + 1] = cand
            added = added + 1
        end
    end
    return added
end

-- What the last /who answered, every entry (guilded too), as candidates.
function RecruitScanner:_ReadWho()
    local n, total = GuildOS.Compat.NumWhoResults()
    local list = {}
    if C_FriendList and C_FriendList.GetWhoInfo then
        for i = 1, n do
            local w = C_FriendList.GetWhoInfo(i)
            if w and w.fullName then
                list[#list + 1] = {
                    name = w.fullName:match("^([^-]+)") or w.fullName, full = w.fullName, level = w.level,
                    class = w.filename, zone = w.area, race = w.raceStr,
                    guilded = (w.fullGuildName ~= nil and w.fullGuildName ~= ""),
                }
            end
        end
    end
    return list, n, total
end

-- /who matches a race or a zone by a part of it, in any case ("Orc" finds a Mag'har Orc).
local function contains(have, want)
    if type(have) ~= "string" or have == "" then return true end   -- nothing to tell by
    return have:lower():find(want:lower(), 1, true) ~= nil
end

-- An answer that is not the slice's: the player's own /who, or another addon's, came back while ours was out.
function RecruitScanner:_IsStray(list, slice)
    for _, c in ipairs(list) do
        local lv = tonumber(c.level)
        if lv and (lv < slice.lmin or lv > slice.lmax) then return true end
        if slice.class and c.class and c.class ~= slice.class then return true end
        if slice.race and not contains(c.race, slice.race) then return true end
        if slice.zone and not contains(c.zone, slice.zone) then return true end
    end
    return false
end

local function isBanned(n) return GuildOS.BanList and GuildOS.BanList:IsBanned(n) end

-- The scanner's own class, when one is picked: every slice asks for it.
local function pickedClass(cfg)
    local cls = next(cfg.classes or {})
    if cls and next(cfg.classes, cls) == nil then return cls end
    return nil
end

-- The filters a sweep was started with: a change starts the next click over.
local function filterKey(cfg)
    return tostring(cfg.minLevel or 0) .. ":" .. tostring(cfg.maxLevel or "") .. ":" .. tostring(pickedClass(cfg) or
        (next(cfg.classes or {}) and "many" or ""))
end

function RecruitScanner:_NewSweep()
    local cfg = GuildOS.db.recruitScanner
    -- Capped at the game's top: a Forever client saved 70 here before it knew its cap (issue #53).
    local cap = GuildOS.Client.maxLevel
    local lo = (cfg.minLevel or 1) > 0 and cfg.minLevel or 1
    local hi = math.max(lo, math.min(cfg.maxLevel or cap, cap))
    local sw = {
        queue = { { lmin = lo, lmax = hi, class = pickedClass(cfg), root = true } },
        index = {}, zones = {}, zoneSeen = {}, races = {}, raceSeen = {},
        sent = 0, answered = 0, truncated = 0, token = 0,
        started = clock(), filters = filterKey(cfg),
    }
    self._sweep = sw
    self._results = {}
    self._whoRaw, self._scanDone = nil, nil   -- what the /who answered, before any filter (audit B13)
    self._whisperQueue = nil    -- a new scan drops a Forever batch left half sent (issue #61)
    self._selected = {}
    self._whoGap = self.SWEEP.gap
    return sw
end

local function sweepActive(sw) return sw ~= nil and not sw.done end

-- Seconds before the next /who may go: 0 when it may. The gap runs from the last /who anyone sent (Compat counts
-- the player's and other addons' too); a doubled gap holds only within its sweep.
function RecruitScanner:SweepWait()
    local _, anyAt = GuildOS.Compat.WhoSeq()
    local last = math.max(self._lastWhoAt or -math.huge, anyAt or -math.huge)
    if last == -math.huge then return 0 end
    local gap = sweepActive(self._sweep) and (self._whoGap or self.SWEEP.gap) or self.SWEEP.gap
    return math.max(0, last + gap - clock())
end

-- The time the sweep has run on screen: a pause does not count.
local function activeTime(sw)
    local paused = sw.pausedAt and (clock() - sw.pausedAt) or 0
    return clock() - sw.started - paused
end

-- Why the sweep stops now, or nil while it goes on.
function RecruitScanner:_SweepOver(sw)
    local P = self.SWEEP
    if sw.stopped then return sw.stopped end
    if #(self._results or {}) >= P.targetUnguilded then return "target" end
    if sw.sent >= P.maxQueries then return "queries" end
    if activeTime(sw) >= P.maxSeconds then return "time" end
    if #sw.queue == 0 then return "done" end
    return nil
end

-- The sweep's state for the panel: nil before any scan; else { k, n, found, truncated, inFlight, wait, done,
-- paused, notAsked }.
function RecruitScanner:SweepStatus()
    local sw = self._sweep
    if not sw then return nil end
    local left = math.max(0, self.SWEEP.maxQueries - sw.sent)
    return {
        k = sw.answered + 1, n = sw.answered + math.min(#sw.queue, left), found = #(self._results or {}),
        truncated = sw.truncated, inFlight = sw.inFlight ~= nil, wait = self:SweepWait(), done = sw.done or false,
        paused = sw.pausedAt ~= nil, notAsked = sw.done and #sw.queue or 0,
    }
end

-- The panel closed: the sweep waits, its time stopped, and the next click goes on with it.
function RecruitScanner:PauseSweep()
    local sw = self._sweep
    if sweepActive(sw) and not sw.pausedAt then sw.pausedAt = clock() end
end

local function resume(sw)
    if sw.pausedAt then
        sw.started = sw.started + (clock() - sw.pausedAt)
        sw.pausedAt = nil
    end
end

-- The panel open again: its time runs again, and the button counts down what is left of the gap.
function RecruitScanner:ResumeSweep()
    local sw = self._sweep
    if not sweepActive(sw) then return end
    resume(sw)
    self:_StartTick(sw)
end

-- Ends the sweep (a new scan asked for, a filter changed): no slice more; one out still gets its answer or timeout.
function RecruitScanner:StopSweep(reason)
    local sw = self._sweep
    if not sweepActive(sw) then return end
    sw.stopped = reason or "stopped"
    if not sw.inFlight then self:_EndSweep(sw, sw.stopped) end
end

-- A filter box or the class changed: the sweep it was for is over.
function RecruitScanner:FiltersChanged()
    local sw = self._sweep
    if sweepActive(sw) and sw.filters ~= filterKey(GuildOS.db.recruitScanner) then self:StopSweep("filters") end
end

-- New scan: the sweep there was ends, and this click starts the next.
function RecruitScanner:NewScan(onDone)
    self:StopSweep("restart")
    return self:Scan(onDone)
end

-- The click: the first slice of a new sweep, or the next one of this. false and why when nothing went
-- ("officer", "busy" while a /who is out, "gap" while the gap runs, or the reason the sweep ended).
function RecruitScanner:Scan(onDone)
    if not GuildOS:IsOfficer() then return false, "officer" end
    if onDone then self._onScanDone = onDone end
    local sw = self._sweep
    if sw and sw.inFlight then return false, "busy" end
    local R = GuildOS.Recruitment
    if R and R._whoBusy then return false, "busy" end    -- the recruitment's own /who is out: one at a time
    if sweepActive(sw) and sw.filters ~= filterKey(GuildOS.db.recruitScanner) then self:StopSweep("filters") end
    if self:SweepWait() > 0 then return false, "gap" end
    if not sweepActive(sw) then sw = self:_NewSweep() end
    resume(sw)
    local over = self:_SweepOver(sw)
    if over then
        self:_EndSweep(sw, over)
        return false, over
    end
    self:_SendSlice(sw, table.remove(sw.queue, 1))
    return true
end

function RecruitScanner:_SendSlice(sw, slice)
    if not self._whoFrame then
        self._whoFrame = CreateFrame("Frame")
        self._whoFrame:SetScript("OnEvent", function(_, event, ...)
            if event == "UI_ERROR_MESSAGE" then RecruitScanner:_OnWhoError(...) else RecruitScanner:_OnWhoEvent() end
        end)
    end
    sw.token = sw.token + 1
    sw.inFlight = slice
    sw.sent = sw.sent + 1
    self._lastWhoAt = clock()
    self._scanBusy = true
    -- The timeout first: whatever happens below, the slice ends and _scanBusy clears (the recruitment's
    -- own /who check yields to it, so a stuck flag would silently stop auto-invite checks).
    local token = sw.token
    GuildOS.Compat.After(self.SWEEP.timeout, function()
        if RecruitScanner._sweep == sw and sw.inFlight and sw.token == token then RecruitScanner:_SliceAnswered(sw, nil) end
    end)
    local ok = pcall(function()
        GuildOS.Compat.RegisterEvent(self._whoFrame, "WHO_LIST_UPDATE")
        GuildOS.Compat.RegisterEvent(self._whoFrame, "UI_ERROR_MESSAGE")
        GuildOS.Compat.SetWhoToUI(true)      -- the quiet window, right before the /who (Forever)
        GuildOS.Compat.SendWho(GuildOS.Compat.WhoFilter(slice))
    end)
    sw.seq = GuildOS.Compat.WhoSeq()         -- ours: another /who after it makes the answer ambiguous
    if not ok then self:_Requeue(sw) end
end

-- The /who that was out is over (answered, timed out or refused): its events off, the quiet window shut.
function RecruitScanner:_CloseQuery(sw)
    if self._whoFrame then
        self._whoFrame:UnregisterEvent("WHO_LIST_UPDATE")
        self._whoFrame:UnregisterEvent("UI_ERROR_MESSAGE")
    end
    GuildOS.Compat.SetWhoToUI(false)
    local slice = sw.inFlight
    sw.inFlight = nil
    self._scanBusy = nil
    return slice
end

-- The slice that was out goes back to the front of the queue, unanswered, to be asked again on the next click.
function RecruitScanner:_Requeue(sw)
    local slice = self:_CloseQuery(sw)
    table.insert(sw.queue, 1, slice)
    self._lastWhoAt = clock()
end

-- WHO_LIST_UPDATE: ours only while a slice is out, only when no other /who went after ours, and only when the
-- answer fits the slice.
function RecruitScanner:_OnWhoEvent()
    local sw = self._sweep
    if not (sw and sw.inFlight) then return end
    if GuildOS.Compat.WhoSeq() > (sw.seq or 0) then
        -- Another /who went while ours was out (the player's own, the Who list's, the roster's Who, another addon's):
        -- which answer this is, nobody can tell.
        self:_Requeue(sw)
        self:_AfterSlice(sw)
        return
    end
    local list, n, total = self:_ReadWho()
    if self:_IsStray(list, sw.inFlight) then return end
    self:_SliceAnswered(sw, list, n, total)
end

-- UI_ERROR_MESSAGE: the server's "too fast" while ours was out doubles the gap and keeps the slice for the next click.
function RecruitScanner:_OnWhoError(...)
    local sw = self._sweep
    if not (sw and sw.inFlight) then return end
    local WQ = GuildOS.WhisperQueue
    local throttled
    if WQ and WQ.IsThrottle then throttled = WQ.IsThrottle(...)
    else
        for i = 1, select("#", ...) do
            if _G.ERR_GENERIC_THROTTLE and select(i, ...) == _G.ERR_GENERIC_THROTTLE then throttled = true end
        end
    end
    if not throttled then return end
    self:_Requeue(sw)
    self._whoGap = math.min(self.SWEEP.maxGap, (self._whoGap or self.SWEEP.gap) * 2)
    GuildOS:Print(string.format(L["The server says too fast: the next slice waits %ds."], self._whoGap))
    self:_AfterSlice(sw)
end

-- The split's lists: the classes this client and faction have, the races seen in answers (in the client's own
-- words) and then the client's own names for the rest, and the zones seen.
function RecruitScanner:_SplitContext(sw)
    local races, seen = {}, {}
    for _, r in ipairs(sw.races) do races[#races + 1] = r; seen[r:lower()] = true end
    for _, r in ipairs(GuildOS.Compat.WhoRaces()) do
        if not seen[r:lower()] then races[#races + 1] = r; seen[r:lower()] = true end
    end
    return { cap = GuildOS.Client.maxLevel, zones = sw.zones, classes = GuildOS.Compat.WhoClasses(), races = races }
end

local function remember(list, set, v)
    if type(v) == "string" and v ~= "" and not set[v] then
        set[v] = true
        list[#list + 1] = v
    end
end

-- A slice's answer (list nil: the timeout): merged, split when full, the sweep ended when its budget is spent.
function RecruitScanner:_SliceAnswered(sw, list, n, total)
    local slice = self:_CloseQuery(sw)
    sw.answered = sw.answered + 1
    self._scanDone = true
    self._whoRaw = (self._whoRaw or 0) + (list and (n or #list) or 0)
    if list and slice then
        self._whoGap = math.max(self.SWEEP.gap, (self._whoGap or self.SWEEP.gap) / 2)
        for _, c in ipairs(list) do
            remember(sw.zones, sw.zoneSeen, c.zone)
            remember(sw.races, sw.raceSeen, c.race)
        end
        self:_Merge(self._results, sw.index, list, GuildOS.db.recruitScanner, isBanned)
        if self:_SliceFull(n or #list, total) then
            local kids = self:_SplitSlice(slice, self:_SplitContext(sw))
            if kids then self:_Enqueue(sw.queue, slice, kids) else sw.truncated = sw.truncated + 1 end
        end
    end
    self:_AfterSlice(sw)
end

function RecruitScanner:_EndSweep(sw, reason)
    if sw.done then return end
    sw.done = reason
    sw.pausedAt = nil
    self._whoGap = self.SWEEP.gap
    local notAsked = #sw.queue
    if notAsked > 0 then
        GuildOS:Print(string.format(L["Scan finished: %d found in %d queries, %d slices not asked."],
            #(self._results or {}), sw.sent, notAsked))
    else
        GuildOS:Print(string.format(L["Scan finished: %d found in %d queries."], #(self._results or {}), sw.sent))
    end
end

-- After a slice: end the sweep if its budget is spent, repaint, and count the gap down on the button. The timer
-- only repaints: the next /who is the player's click.
function RecruitScanner:_AfterSlice(sw)
    if not sw.done then
        local over = self:_SweepOver(sw)
        if over then self:_EndSweep(sw, over) end
    end
    if self._onScanDone then GuildOS:SafeCall(self._onScanDone) end
    self:_StartTick(sw)
end

-- The button's countdown: a repaint a second while the gap runs, on screen only.
function RecruitScanner:_StartTick(sw)
    if not sw or sw.done or sw.ticking or sw.pausedAt or not self._onScanDone then return end
    sw.ticking = true
    local function tick()
        if RecruitScanner._sweep ~= sw or sw.done or sw.inFlight or sw.pausedAt then sw.ticking = nil; return end
        if RecruitScanner._onScanDone then GuildOS:SafeCall(RecruitScanner._onScanDone) end
        if RecruitScanner:SweepWait() > 0 then GuildOS.Compat.After(1, tick) else sw.ticking = nil end
    end
    GuildOS.Compat.After(1, tick)
end

function RecruitScanner:GetResults() return self._results or {} end

-- Whether the last scan's /who came back with nobody at all on WoW: Forever (audit B13, issue #45): there the client
-- may block a /who an addon sends, so an empty list would read as "nobody is online". Never elsewhere.
function RecruitScanner:WhoMaybeBlocked()
    if GuildOS:RealmBound() then return false end
    return self._scanDone == true and (self._whoRaw or 0) == 0
end

----------------------------------------------------------------------
-- Mass-whisper (throttled, cooldown, batch-capped)
----------------------------------------------------------------------
-- The guild invites of a batch (#474): through the recruitment's own path, the officer action queue (a key press or
-- a click of its toast), and on WoW: Forever the /ginvite line to copy. Without the recruitment module, nothing.
function RecruitScanner:_InvitePlan(plan)
    local R = GuildOS.Recruitment
    if not (R and R._DoInvite) then return 0 end
    local n = 0
    for _, w in ipairs(plan) do
        local short = w.name:match("^([^-]+)") or w.name
        R:_DoInvite(short, { full = w.full or w.name, note = GuildOS.L["Found by the recruit scanner."] })
        n = n + 1
    end
    return n
end

-- The selected players, as the mode says (#474): whispered, whispered and invited, or invited. Never one contacted
-- within the cooldown (by any officer, #686), banned or on the do-not-whisper list; at most batchMax.
function RecruitScanner:WhisperSelected(names)
    if not GuildOS:IsOfficer() then return end
    local cfg = GuildOS.db.recruitScanner
    local mode = cfg.mode or "whisper"
    local text = (cfg.templates and self:CurrentTemplate().text) or cfg.template
    local plan = {}
    for _, name in ipairs(names or {}) do
        if #plan >= (cfg.batchMax or 10) then break end
        -- Banned again at the click: a ban may have arrived since the scan, and on retail a name
        -- without a realm is this realm's player, whoever the scan listed (issue #184).
        local banned = GuildOS.BanList and GuildOS.BanList:IsBanned(name)
        if not self:Contacted(name) and not banned and not self:Blocked(name) then
            local cand
            for _, r in ipairs(self._results) do if self:Addr(r) == name then cand = r; break end end
            plan[#plan + 1] = { name = name, full = cand and cand.full,
                                msg = self:_ExpandTemplate(text, cand or { name = name }) }
        end
    end
    if #plan == 0 then return end
    for _, w in ipairs(plan) do if self._selected then self._selected[w.name] = nil end end
    if mode == "invite" then
        local names_ = {}
        for _, w in ipairs(plan) do names_[#names_ + 1] = w.name end
        self:_Remember(names_)
        local n = self:_InvitePlan(plan)
        GuildOS:Print(string.format(GuildOS.L["Inviting %d candidate(s)…"], n))
        return
    end
    if mode == "both" then self:_InvitePlan(plan) end
    if GuildOS.Compat.NeedsHardware("whisper") then
        -- WoW: Forever drops a whisper sent from a timer (issue #61): the first goes out in
        -- this click, the rest one per click on "Whisper next", or one per key press of the
        -- officer action queue's binding or click of its toast (#449).
        self._whisperQueue = plan
        self:WhisperNext()
        local AQ = GuildOS.ActionQueue
        if AQ then
            for _, w in ipairs(plan) do
                local name = w.name
                AQ:Add({ kind = "whisper", key = "scan:" .. name, name = name,
                         valid = function() return self:_Waiting(name) end,
                         run = function() return self:_WhisperOne(name) end })
            end
        end
        if #plan > 0 then
            GuildOS:Print(string.format(GuildOS.L["%d more: click Whisper next to send each one."], #plan))
        end
        return
    end
    local sent = {}
    for i, w in ipairs(plan) do
        sent[#sent + 1] = w.name
        GuildOS.Compat.After(i * 1.5, function()    -- throttle: 1.5s between whispers
            SendChatMessage(w.msg, "WHISPER", nil, w.name)
        end)
    end
    self:_Remember(sent)
    GuildOS:Print(string.format(GuildOS.L["Whispering %d candidate(s)…"], #plan))
end

-- Whispers waiting for a click (WoW: Forever).
function RecruitScanner:PendingWhispers()
    return self._whisperQueue and #self._whisperQueue or 0
end

-- Whether `name`'s whisper still waits (a new scan drops the batch).
function RecruitScanner:_Waiting(name)
    for _, w in ipairs(self._whisperQueue or {}) do
        if w.name == name then return true end
    end
    return false
end

-- One whisper waiting, by name, taken off the list: the officer action queue's key press (#449). Whether it went.
function RecruitScanner:_WhisperOne(name)
    local q = self._whisperQueue or {}
    for i, w in ipairs(q) do
        if w.name == name then
            table.insert(q, 1, table.remove(q, i))
            self:WhisperNext()
            return true
        end
    end
    return false
end

-- The click: send the next whisper waiting. Returns how many are left.
function RecruitScanner:WhisperNext()
    local q = self._whisperQueue
    local w = q and table.remove(q, 1)
    if w and GuildOS.ActionQueue then GuildOS.ActionQueue:Remove("scan:" .. w.name) end
    if w then
        -- The click sends it, and the WhisperQueue counts it against WoW: Forever's limit (issue #393).
        local queue = GuildOS.WhisperQueue
        if queue then queue:SendNow(w.name, w.msg) else SendChatMessage(w.msg, "WHISPER", nil, w.name) end
        self:_Remember({ w.name })
    end
    return self:PendingWhispers()
end

----------------------------------------------------------------------
-- Reply inbox
----------------------------------------------------------------------
function RecruitScanner:_RegisterEvents()
    local f = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_WHISPER")
    f:SetScript("OnEvent", function(_, _, msg, author)
        if GuildOS.Compat.IsSecret(msg, author) then return end  -- chat in lockdown: nothing readable
        local short = author and (author:match("^([^-]+)") or author)
        if short and RecruitScanner:_RepliedTo(author) then
            local inbox = GuildOS.db.recruitScanner.inbox
            table.insert(inbox, 1, { name = short, msg = msg, ts = GetServerTime() })
            while #inbox > 200 do table.remove(inbox) end
        end
    end)
end

-- Whether a whisper from `author` answers this officer's scanner: contacted this session, or by this officer within
-- REPLY_DAYS (#686: a reply after a /reload used to be lost).
function RecruitScanner:_RepliedTo(author)
    if self._contactCd[contactKey(author)] then return true end
    local RC = GuildOS.RecruitContacts
    if not RC then return false end
    local at, by = RC:Last(author)
    if not at or GetServerTime() - at > self.REPLY_DAYS * 86400 then return false end
    local me = GuildOS.Compat.PlayerName()
    return by == nil or by == me or (me and by:match("^([^-]+)") == me:match("^([^-]+)"))
end

-- A reply stays in the inbox two weeks: kept forever, the Now tab's "applicants waiting" counted
-- every whisper ever received and never went away (issue #311).
RecruitScanner.INBOX_KEEP_SEC = 14 * 86400

function RecruitScanner:_ExpireInbox()
    local cfg = GuildOS.db and GuildOS.db.recruitScanner
    local inbox = cfg and cfg.inbox
    if type(inbox) ~= "table" then return end
    local cutoff = GetServerTime() - self.INBOX_KEEP_SEC
    for i = #inbox, 1, -1 do
        local e = inbox[i]
        if type(e) ~= "table" or (tonumber(e.ts) or 0) < cutoff then table.remove(inbox, i) end
    end
end

function RecruitScanner:GetInbox()
    self:_ExpireInbox()
    return (GuildOS.db.recruitScanner and GuildOS.db.recruitScanner.inbox) or {}
end

-- Opening the inbox view reads it: only replies newer than this count as waiting (issue #311).
function RecruitScanner:MarkInboxRead()
    local cfg = GuildOS.db and GuildOS.db.recruitScanner
    if cfg then cfg.inboxReadAt = GetServerTime() end
end

-- The inbox view's Clear button (issue #311).
function RecruitScanner:ClearInbox()
    local cfg = GuildOS.db and GuildOS.db.recruitScanner
    if not cfg then return end
    cfg.inbox = {}
    cfg.inboxReadAt = GetServerTime()
end

----------------------------------------------------------------------
-- Whisper-selected confirmation (standard Blizzard popup; avoids an
-- accidental mass-whisper). Registered once at file load — same pattern
-- as UI/CalendarPanel.lua's GUILDOS_CALENDAR_DELETE.
----------------------------------------------------------------------
if not GuildOS.Dialogs["GUILDOS_SCOUT_WHISPER_CONFIRM"] then
    GuildOS.Dialogs["GUILDOS_SCOUT_WHISPER_CONFIRM"] = {
        text = L["Whisper %d players?"],
        button1 = YES, button2 = NO,
        OnAccept = function(dlg, data, data2)
            local names = data or (dlg and dlg.data)
            if names then RecruitScanner:WhisperSelected(names) end
            -- Repaint the panel that asked, so a Forever batch shows "Whisper next" (issue #61).
            local refresh = data2 or (dlg and dlg.data2)
            if type(refresh) == "function" then GuildOS:SafeCall(refresh) end
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
end

-- A name for a new filter or template (#474), and the question before one is deleted. `data`: { kind, refresh,
-- default } / { kind, name | id, refresh }.
local function scoutName(data, text)
    if type(data) ~= "table" then return end
    local ok
    if data.kind == "filter" then ok = RecruitScanner:SaveFilter(text)
    else ok = RecruitScanner:AddTemplate(text) ~= nil end
    if not ok then GuildOS:Print(L["That name can't be saved (empty, or the list is full)."]) end
    RecruitScanner:RefreshPanels(true)
end
if not GuildOS.Dialogs["GUILDOS_SCOUT_NAME"] then
    GuildOS.Dialogs["GUILDOS_SCOUT_NAME"] = {
        text = "%s",
        button1 = L["Save"], button2 = L["Cancel"],
        hasEditBox = true, maxLetters = RecruitScanner.NAME_MAX,
        OnShow = function(dlg, data)
            local box = GuildOS.Compat.PopupEditBox and GuildOS.Compat.PopupEditBox(dlg) or (dlg and dlg.editBox)
            data = data or (dlg and dlg.data)
            if box then box:SetText(type(data) == "table" and data.default or "") end
        end,
        OnAccept = function(dlg, data)
            local box = GuildOS.Compat.PopupEditBox and GuildOS.Compat.PopupEditBox(dlg) or (dlg and dlg.editBox)
            scoutName(data or (dlg and dlg.data), box and box:GetText() or "")
        end,
        EditBoxOnEnterPressed = function(box, data)
            local dlg = box:GetParent()
            scoutName(data or (dlg and dlg.data), box:GetText() or "")
            if dlg then dlg:Hide() end
        end,
        timeout = 0, whileDead = true, hideOnEscape = true,
    }
end
if not GuildOS.Dialogs["GUILDOS_SCOUT_DELETE"] then
    GuildOS.Dialogs["GUILDOS_SCOUT_DELETE"] = {
        text = "%s",
        button1 = L["Delete"], button2 = L["Cancel"], danger = true,
        OnAccept = function(dlg, data)
            data = data or (dlg and dlg.data)
            if type(data) ~= "table" then return end
            if data.kind == "filter" then RecruitScanner:DeleteFilter(data.name)
            else RecruitScanner:DeleteTemplate(data.id) end
            RecruitScanner:RefreshPanels(true)
        end,
        timeout = 0, whileDead = true, hideOnEscape = true,
    }
end

-- Every scanner screen built, repainted (a contact or a block came from another officer, #686). `fields`: their
-- boxes, the template and the filters read again too (a filter or template saved or deleted).
function RecruitScanner:RefreshPanels(fields)
    for _, f in ipairs(self._panels or {}) do
        if fields and f.syncFields then GuildOS:SafeCall(f.syncFields) end
        if f._scannerRefresh then GuildOS:SafeCall(f._scannerRefresh) end
    end
end

----------------------------------------------------------------------
-- UI (embeddable content + a self-contained popup wrapper — mirrors
-- Modules/Bulletin.lua:Show()). BuildInto() builds every scanner widget
-- as a child of whatever container it's given (the popup body, or a
-- Recruitment-tab sub-panel); Show() just supplies the popup chrome.
--
-- Layout (full-width; see docs/superpowers approved mock):
--   row 1  filters bar: min/max level, class cycle, Scan · "N found" (right)
--   ------ separator
--   row 2  view toggle: Results/Inbox tabs · Select all + "N selected" (right)
--   row 3  column header (Results view only) + separator
--   row 4  THE HERO: full-width, full-height scrolling list
--   ------ footer (pinned to the container bottom)
--          template label/hint, full-width template box, Whisper button
----------------------------------------------------------------------
local ROW_HEIGHT = 26   -- a row holds its 24 px action button (SP.HIT, #686 review)

-- Widgets reused across redraws (memory audit): a frame, texture or text the client makes is never freed,
-- so a redraw takes the ones the last one made, by the part each plays (`key`), makes only what is missing
-- and hides what is left over. Take returns the widget and whether it was reused. Kept local to the file:
-- the tools load screens one at a time, under a stubbed UI.
local function NewPool()
    local made, used, pool = {}, {}, {}
    function pool.Begin() for k in pairs(used) do used[k] = 0 end end
    function pool.Take(key, make)
        local n = (used[key] or 0) + 1
        used[key] = n
        local list = made[key]
        if not list then list = {}; made[key] = list end
        local w = list[n]
        if w then
            w:ClearAllPoints()
            w:Show()
            return w, true
        end
        w = make()
        list[n] = w
        return w, false
    end
    function pool.End()
        for key, list in pairs(made) do
            for i = (used[key] or 0) + 1, #list do list[i]:Hide() end
        end
    end
    return pool
end


----------------------------------------------------------------------
-- Build all scanner controls (filters, Scan button, Results/Inbox tabs,
-- results list, template box, Whisper button) as children of `container`.
-- Safe to call more than once overall (e.g. popup body + an embedded
-- sub-tab), but a second call on the SAME container is a no-op, guarded
-- by container._scannerBuilt.
----------------------------------------------------------------------
function RecruitScanner:BuildInto(container)
    if not container then return end
    if container._scannerBuilt then return container._scannerRefresh end
    container._scannerBuilt = true
    local pool = NewPool()   -- this container's list rows (memory audit)

    local UI = GuildOS.UI
    -- Embedded in the Officers' Room it sits on a parchment card: the paper's inks and parts (UI/Kit.lua).
    local Kit = rawget(GuildOS, "Kit")
    -- Its card is parchment wherever it is built (the Officers' Room's area or the popup's body).
    local onPaper = Kit and true or false
    local C = onPaper and Kit.PAPER or GuildOS.Colors
    local function checkbox(parent, text, size)
        if onPaper then return Kit:Checkbox(parent, text, size) end
        return UI:CreateCheckbox(parent, text, size)
    end
    -- UI.GAP (#371), read the way Layout.lua reads UI.SCROLL_GUTTER: a stubbed UI in the tools
    -- answers something else for it.
    local GAP = type(UI.GAP) == "number" and UI.GAP or 8
    local f = container
    -- Forward-declared: the button handlers below close over this LOCAL
    -- (not a shared self.uiRefresh) so each container's controls always
    -- repaint that same container — never a different popup/embed built
    -- later, which would otherwise steal a single shared refresh slot.
    local refresh

    -- Officer gate is checked once at build time (mirrors Bulletin.lua's
    -- officer-only post box): non-officers get a static notice and no
    -- controls are ever created for them.
    f.isOfficer = GuildOS:IsOfficer()
    if not f.isOfficer then
        local W = GuildOS.Colors.textSoft
        local notice = UI:CreateText(f, L["Officers only."], 12, W.r, W.g, W.b)
        notice:SetPoint("TOPLEFT", 0, -GAP)
    else
        self._selected = self._selected or {}
        self._view = self._view or "results"
        local cfg = GuildOS.db.recruitScanner
        cfg.classes = cfg.classes or {}
        self:_MigrateTemplates(cfg)

        ------------------------------------------------------------
        -- One card on a board (UI/Forms.lua, the mockup's "Scanner of players without a guild"): a saved filter
        -- and its buttons; the filters as fields above their boxes and Scan beside them; New, Contacted, Replies
        -- and Do not whisper as pills (#686); the table; then the template, the mode, the cooldown and the action
        -- at the card's bottom right (#474).
        ------------------------------------------------------------
        local Forms = GuildOS.Forms
        local board = UI:CreateBoard(f, { name = "GuildOSRecruitScannerBoard" })
        local card = board:Card(L["Scanner of players without a guild"], { fill = true })
        f.board = board
        local BTN_H = 24

        -- The saved filter (#474): picking one applies its levels, classes, template and mode.
        local filterDd = UI:CreateDropdown(card, 170, BTN_H)
        filterDd:SetPlaceholder(L["Custom"])
        local function paintFilters()
            local opts = { { value = "", text = L["Custom"] } }
            for _, n in ipairs(RecruitScanner:FilterNames()) do opts[#opts + 1] = { value = n, text = n } end
            filterDd:SetOptions(opts)
            filterDd:SetValue(cfg.filterName or "")
        end
        filterDd.onSelect = function(_, v)
            if v and v ~= "" then RecruitScanner:ApplyFilter(v) else cfg.filterName = nil end
            if f.syncFields then f.syncFields() end
            GuildOS:SafeCall(refresh)
        end
        f.filterDd = filterDd
        local saveFilterBtn = Forms:SmallButton(card, L["Save filter…"])
        saveFilterBtn:SetScript("OnClick", function()
            GuildOS:ShowDialog("GUILDOS_SCOUT_NAME", L["Name this filter (levels, classes, template and mode):"], nil,
                { kind = "filter", refresh = refresh, default = cfg.filterName })
        end)
        f.saveFilterBtn = saveFilterBtn
        local delFilterBtn = Forms:SmallButton(card, L["Delete"], "ghost")
        delFilterBtn:SetScript("OnClick", function()
            if not cfg.filterName then return end
            GuildOS:ShowDialog("GUILDOS_SCOUT_DELETE", string.format(L["Delete the filter %s?"], cfg.filterName), nil,
                { kind = "filter", name = cfg.filterName, refresh = refresh })
        end)
        f.delFilterBtn = delFilterBtn
        local filterF = Forms:MakeField(card, L["Saved filter"], filterDd); filterF.fw = 190
        card:Inline({ filterF, saveFilterBtn, delFilterBtn })

        -- A change by hand: the filter picked is no longer what the boxes say.
        local function edited()
            cfg.filterName = nil
            filterDd:SetValue("")
            RecruitScanner:FiltersChanged()   -- another range or class: the next click starts over (#467)
            GuildOS:SafeCall(refresh)
        end

        local minBox = UI:CreateInput(card, 60, BTN_H, { numeric = true, max = 2, justify = "CENTER" })
        minBox:SetText(tostring(cfg.minLevel or 0))
        local function commitMin(s)
            local v = math.max(0, math.min(GuildOS.Client.maxLevel, tonumber(s:GetText()) or 0))
            s:SetText(tostring(v))
            s:ClearFocus()
            if v ~= cfg.minLevel then cfg.minLevel = v; edited() end
        end
        minBox:SetScript("OnEnterPressed", commitMin)
        minBox:HookScript("OnEditFocusLost", commitMin)

        local maxBox = UI:CreateInput(card, 60, BTN_H, { numeric = true, max = 2, justify = "CENTER" })
        local cap = GuildOS.Client.maxLevel
        maxBox:SetText(tostring(math.min(cfg.maxLevel or cap, cap)))
        local function commitMax(s)
            local v = math.max(0, math.min(cap, tonumber(s:GetText()) or cap))
            s:SetText(tostring(v))
            s:ClearFocus()
            if v ~= cfg.maxLevel then cfg.maxLevel = v; edited() end
        end
        maxBox:SetScript("OnEnterPressed", commitMax)
        maxBox:HookScript("OnEditFocusLost", commitMax)

        -- The classes (#474): any, or several, ticked in a menu that stays open. One class: the /who asks for it;
        -- several: the results are filtered here.
        local classBtn = UI:CreateDropdown(card, 150, BTN_H)
        local function classNameFor(cls)
            return cls and (LOCALIZED_CLASS_NAMES_MALE[cls] or cls) or L["Any"]
        end
        local function paintClassBtn()
            local picked = {}
            for _, cls in ipairs((GuildOS.Recruitment and GuildOS.Recruitment.CLASSES) or {}) do
                if cfg.classes[cls] then picked[#picked + 1] = cls end
            end
            for cls in pairs(cfg.classes) do
                local listed = false
                for _, p in ipairs(picked) do if p == cls then listed = true end end
                if not listed then picked[#picked + 1] = cls end
            end
            local text = (#picked == 0 and L["Any"]) or (#picked == 1 and classNameFor(picked[1]))
                or (#picked == 2 and (classNameFor(picked[1]) .. ", " .. classNameFor(picked[2])))
                or string.format(L["%d classes"], #picked)
            classBtn:SetOptions({ { value = "label", text = text } })
            classBtn:SetValue("label")
        end
        classBtn:SetScript("OnClick", function(btn)
            GuildOS.Compat.ShowMenu("GuildOSScannerClassMenu", btn, function(add)
                add({ text = L["Any"], radio = true, keepOpen = true,
                      checked = function() return next(cfg.classes) == nil end,
                      func = function() cfg.classes = {}; paintClassBtn(); edited() end })
                for _, cls in ipairs((GuildOS.Recruitment and GuildOS.Recruitment.CLASSES) or {}) do
                    add({ text = classNameFor(cls), keepOpen = true,
                          checked = function() return cfg.classes[cls] == true end,
                          func = function()
                              cfg.classes[cls] = (not cfg.classes[cls]) or nil
                              paintClassBtn()
                              edited()
                          end })
                end
            end)
        end)
        paintClassBtn()
        f.classBtn = classBtn

        -- Scan, then "Next slice (k/N)": every /who of the sweep is one click (#467). A click while one is out or
        -- the gap runs does nothing; the button is off and counts the gap down meanwhile.
        local scanBtn = UI:CreateButton(card, L["Scan"], 140, BTN_H)
        UI:SetButtonVariant(scanBtn, "primary")
        scanBtn:SetScript("OnClick", function()
            RecruitScanner:Scan(function()
                GuildOS:SafeCall(refresh)
            end)
            GuildOS:SafeCall(refresh) -- immediate busy-state repaint
        end)
        f.scanBtn = scanBtn
        -- While a sweep goes on: end it and start another with this click.
        local newScanBtn = Forms:SmallButton(card, L["New scan"])
        newScanBtn:SetScript("OnClick", function()
            RecruitScanner:NewScan(function() GuildOS:SafeCall(refresh) end)
            GuildOS:SafeCall(refresh)
        end)
        f.newScanBtn = newScanBtn
        local foundText = UI:CreateText(card, string.format(L["%d found"], 0), 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
        foundText:SetSize(170, BTN_H)
        foundText:SetJustifyH("LEFT")
        f.foundText = foundText
        local minF = Forms:MakeField(card, L["Min level"], minBox); minF.fw = 90
        local maxF = Forms:MakeField(card, L["Max level"], maxBox); maxF.fw = 90
        local classF = Forms:MakeField(card, L["Classes"], classBtn); classF.fw = 170
        card:Inline({ minF, maxF, classF, scanBtn, newScanBtn, foundText })

        -- New / Contacted / Replies / Do not whisper as pills (#686); Clear on the replies; select all and the
        -- count at the right.
        local function pill(view, text)
            local p = Forms:Pill(card, text)
            p:SetScript("OnClick", function()
                self._view = view
                GuildOS:SafeCall(refresh)
            end)
            return p
        end
        local resultsTab = pill("results", L["New"])
        local contactedTab = pill("contacted", L["Contacted"])
        local inboxTab = pill("inbox", L["Replies"])
        local blockedTab = pill("blocked", L["Do not whisper"])
        f.tabs = { results = resultsTab, contacted = contactedTab, inbox = inboxTab, blocked = blockedTab }
        -- Replies view only: empties it, so old replies stop reading as applicants (issue #311).
        local clearBtn = Forms:SmallButton(card, L["Clear"])
        clearBtn:SetScript("OnClick", function()
            RecruitScanner:ClearInbox()
            GuildOS:SafeCall(refresh)
        end)
        f.clearBtn = clearBtn
        local selectAllCb = checkbox(card, L["Select all"], 16)
        selectAllCb:SetWidth(16 + 6 + (selectAllCb.label:GetStringWidth() or 50) + 4)
        selectAllCb.checkbox.onChanged = function(_, checked)
            -- Only the new ones: a player contacted within the cooldown is never in a batch (#686).
            local fresh = RecruitScanner:Split()
            for _, cand in ipairs(fresh) do
                local who = RecruitScanner:Addr(cand)
                if checked then self._selected[who] = true else self._selected[who] = nil end
            end
            GuildOS:SafeCall(refresh)
        end
        f.selectAllCb = selectAllCb
        local selectedText = UI:CreateText(card, string.format(L["%d selected"], 0), 11,
            C.textSoft.r, C.textSoft.g, C.textSoft.b)
        selectedText:SetJustifyH("RIGHT")
        selectedText:SetWordWrap(false)
        f.selectedText = selectedText
        local viewRow = CreateFrame("Frame", nil, card)
        viewRow:SetSize(1, 22)
        local pills = { resultsTab, contactedTab, inboxTab, blockedTab }
        for _, w in ipairs(pills) do w:SetParent(viewRow) end
        for _, w in ipairs({ clearBtn, selectAllCb, selectedText }) do w:SetParent(viewRow) end
        card:Add(viewRow, { gap = 12, place = function(_, w)
            local x = 0
            for i, p in ipairs(pills) do
                p:ClearAllPoints(); p:SetPoint("LEFT", viewRow, "LEFT", x, 0)
                x = x + (p:GetWidth() or 60) + (i < #pills and 6 or 10)
            end
            clearBtn:ClearAllPoints(); clearBtn:SetPoint("LEFT", viewRow, "LEFT", x, 0)
            local leftW = x + (clearBtn:IsShown() and (clearBtn:GetWidth() or 50) or 0)
            selectedText:ClearAllPoints(); selectedText:SetPoint("RIGHT", viewRow, "RIGHT", 0, 0)
            selectedText:SetWidth(100)
            selectAllCb:ClearAllPoints(); selectAllCb:SetPoint("RIGHT", selectedText, "LEFT", -10, 0)
            local fits = leftW + 20 + (selectAllCb:GetWidth() or 80) + 110 <= w
            selectAllCb:SetShown(fits and self._view == "results")
            selectedText:SetShown(leftW + 20 + 100 <= w)
            viewRow:SetSize(math.max(1, w), 22)
            return 22
        end })

        -- The table: a header for each view but the replies, then the list, filling the card.
        local function header(view, cols)
            local h = Forms:TableHeader(card, cols)
            card:Add(h, { h = 20, wide = true, gap = 8, shown = function() return self._view == view end })
            return h
        end
        f.colHeader = {
            header("results", { { L["Player"], 30 }, { L["Lvl"], 240 }, { L["Class"], 290 }, { L["Zone"], 410 } }),
            header("contacted", { { L["Player"], 30 }, { L["Lvl"], 240 }, { L["Class"], 290 }, { L["Last contact"], 410 } }),
            header("blocked", { { L["Player"], 4 }, { L["Added"], 240 }, { L["By"], 340 } }),
        }
        local holder = card:Body(ROW_HEIGHT * 4, { gap = 2 })
        local scroll, child = UI:CreateScrollFrame(holder, "GuildOSRecruitScannerScroll")
        scroll:SetAllPoints()
        UI:BindScrollChildWidth(scroll, child)
        f.child = child
        f.holder = holder

        -- The template (#474): which one, a new one, delete it; the text of the one picked under them.
        local tmplDd = UI:CreateDropdown(card, 170, BTN_H)
        local function paintTemplates()
            local opts = {}
            for _, t in ipairs(RecruitScanner:Templates()) do opts[#opts + 1] = { value = t.id, text = t.name } end
            tmplDd:SetOptions(opts)
            tmplDd:SetValue(RecruitScanner:CurrentTemplate().id)
        end
        local tmplBox = UI:CreateInput(card, 200, BTN_H, { max = RecruitScanner.TEMPLATE_MAX })
        tmplDd.onSelect = function(_, id)
            RecruitScanner:UseTemplate(id)
            tmplBox:SetText(RecruitScanner:CurrentTemplate().text or "")
            if cfg.filterName then edited() end
        end
        f.tmplDd = tmplDd
        local newTmplBtn = Forms:SmallButton(card, L["New template…"])
        newTmplBtn:SetScript("OnClick", function()
            GuildOS:ShowDialog("GUILDOS_SCOUT_NAME", L["Name the new template (it starts as a copy of this one):"], nil,
                { kind = "template", refresh = refresh })
        end)
        local delTmplBtn = Forms:SmallButton(card, L["Delete"], "ghost")
        delTmplBtn:SetScript("OnClick", function()
            local t = RecruitScanner:CurrentTemplate()
            if #RecruitScanner:Templates() <= 1 then return end
            GuildOS:ShowDialog("GUILDOS_SCOUT_DELETE", string.format(L["Delete the template %s?"], t.name), nil,
                { kind = "template", id = t.id, refresh = refresh })
        end)
        f.delTmplBtn = delTmplBtn

        -- What the batch does (#474), and when a player may be contacted again (#686).
        local modeDd = UI:CreateDropdown(card, 160, BTN_H)
        modeDd:SetOptions({ { value = "whisper", text = L["Whisper only"] },
                            { value = "both", text = L["Whisper + invite"] },
                            { value = "invite", text = L["Invite only"] } })
        modeDd:SetValue(cfg.mode)
        modeDd.onSelect = function(_, v)
            cfg.mode = v
            if cfg.filterName then edited() else GuildOS:SafeCall(refresh) end
        end
        f.modeDd = modeDd
        local cdDd = UI:CreateDropdown(card, 130, BTN_H)
        local cdOpts = {}
        for _, d in ipairs(RecruitScanner.COOLDOWN_DAYS) do
            cdOpts[#cdOpts + 1] = { value = d, text = d == 0 and L["Never again"]
                or (d == 1 and L["1 day"] or string.format(L["%d days"], d)) }
        end
        cdDd:SetOptions(cdOpts)
        cdDd:SetValue(cfg.cooldownDays)
        cdDd.onSelect = function(_, v)
            cfg.cooldownDays = v
            GuildOS:SafeCall(refresh)
        end
        f.cdDd = cdDd
        local tmplF = Forms:MakeField(card, L["Template"], tmplDd); tmplF.fw = 190
        local modeF = Forms:MakeField(card, L["Mode"], modeDd); modeF.fw = 170
        local cdF = Forms:MakeField(card, L["Contact again after"], cdDd); cdF.fw = 150
        card:Inline({ tmplF, newTmplBtn, delTmplBtn, modeF, cdF }, { gap = 12 })

        tmplBox:SetText(RecruitScanner:CurrentTemplate().text or "")
        local function commitTemplate(s)
            RecruitScanner:SetTemplateText(s:GetText())
            s:ClearFocus()
        end
        tmplBox:SetScript("OnEnterPressed", commitTemplate)
        tmplBox:HookScript("OnEditFocusLost", commitTemplate)
        f.tmplBox = tmplBox
        f.msgField = card:Field(L["Message"], tmplBox, { hint = L["Tokens: {NAME} {GUILD} {CLASS} {LEVEL}"], gap = 8 })
        local whisperBtn = UI:CreateButton(card, string.format(L["Whisper selected (%d)"], 0), 190, 26)
        UI:SetButtonVariant(whisperBtn, "primary")
        whisperBtn:SetScript("OnClick", function()
            -- WoW: Forever: the last batch's whispers go out one per click (issue #61).
            if RecruitScanner:PendingWhispers() > 0 then
                RecruitScanner:WhisperNext()
                GuildOS:SafeCall(refresh)
                return
            end
            local names = {}
            for name in pairs(self._selected) do names[#names + 1] = name end
            if #names == 0 then return end
            local dlg = GuildOS:ShowDialog("GUILDOS_SCOUT_WHISPER_CONFIRM", #names, nil, names)
            if dlg then dlg.data, dlg.data2 = names, refresh end
        end)
        f.whisperBtn = whisperBtn
        card:Actions({ whisperBtn })

        -- A saved filter picked: its boxes, its template and its mode on screen.
        f.syncFields = function()
            minBox:SetText(tostring(cfg.minLevel or 0))
            maxBox:SetText(tostring(math.min(cfg.maxLevel or cap, cap)))
            paintClassBtn()
            paintTemplates()
            tmplBox:SetText(RecruitScanner:CurrentTemplate().text or "")
            modeDd:SetValue(cfg.mode)
            cdDd:SetValue(cfg.cooldownDays)
            paintFilters()
        end
        f.syncFields()
    end

    refresh = function()
        -- Off screen nothing is drawn: OnShow draws it (memory audit; IsShown is true under a hidden window).
        if not f:IsVisible() or not f.isOfficer then return end

        local cfg = GuildOS.db.recruitScanner
        local sweep = RecruitScanner:SweepStatus()
        local wait = math.ceil(RecruitScanner:SweepWait())
        if RecruitScanner._scanBusy then
            f.scanBtn:Disable()
            f.scanBtn.label:SetText(L["Scanning…"])
        elseif wait > 0 then
            f.scanBtn:Disable()
            f.scanBtn.label:SetText(string.format(L["Wait %ds"], wait))
        elseif sweep and not sweep.done then
            f.scanBtn:Enable()
            f.scanBtn.label:SetText(string.format(L["Next slice (%d/%d)"], sweep.k, math.max(sweep.k, sweep.n)))
        else
            f.scanBtn:Enable()
            f.scanBtn.label:SetText(L["Scan"])
        end
        for view, tab in pairs(f.tabs) do GuildOS.Forms:SetOn(tab, view == self._view) end

        f.newScanBtn:SetShown(sweep ~= nil and not sweep.done)
        if RecruitScanner._scanBusy or wait > 0 then f.newScanBtn:Disable() else f.newScanBtn:Enable() end
        local results = RecruitScanner:GetResults()
        local fresh, contacted = RecruitScanner:Split(results)
        local found = string.format(L["%d found"], #results)
        if sweep and sweep.truncated > 0 then found = found .. " · " .. string.format(L["%d truncated"], sweep.truncated) end
        f.foundText:SetText(found)
        local RC = GuildOS.RecruitContacts
        local blockedN = RC and RC:BlockedCount() or 0
        f.tabs.results.label:SetText(string.format(L["New (%d)"], #fresh))
        f.tabs.contacted.label:SetText(string.format(L["Contacted (%d)"], #contacted))
        f.tabs.blocked.label:SetText(string.format(L["Do not whisper (%d)"], blockedN))
        f.tabs.blocked:SetShown(RC ~= nil)
        for _, p in pairs(f.tabs) do GuildOS.Forms:FitPill(p) end
        f.delFilterBtn:SetShown(cfg.filterName ~= nil)
        f.delTmplBtn:SetShown(#RecruitScanner:Templates() > 1)

        -- Only the new ones stay selected: a player contacted or put on the list since is dropped (#686).
        local freshSet = {}
        for _, cand in ipairs(fresh) do freshSet[RecruitScanner:Addr(cand)] = true end
        local selCount = 0
        for who in pairs(self._selected) do
            if freshSet[who] then selCount = selCount + 1 else self._selected[who] = nil end
        end
        f.selectedText:SetText(string.format(L["%d selected"], selCount))
        local pendingW = RecruitScanner:PendingWhispers()
        local verb = (cfg.mode == "invite" and L["Invite selected (%d)"])
            or (cfg.mode == "both" and L["Whisper + invite (%d)"]) or L["Whisper selected (%d)"]
        f.whisperBtn.label:SetText(pendingW > 0 and string.format(L["Whisper next (%d)"], pendingW)
                                   or string.format(verb, selCount))

        -- Invite only sends no message: its box is off and says why (#686 review).
        local inviteOnly = cfg.mode == "invite"
        if f.tmplBox.SetEnabled then f.tmplBox:SetEnabled(not inviteOnly) end
        if f.tmplBox.SetAlpha then f.tmplBox:SetAlpha(inviteOnly and 0.5 or 1) end
        if f.msgField and f.msgField.hint then
            f.msgField.hint:SetText(inviteOnly and L["Invite only sends no message: pick a mode with a whisper to use it."]
                or L["Tokens: {NAME} {GUILD} {CLASS} {LEVEL}"])
        end

        local view = self._view
        f.clearBtn:SetShown(view == "inbox")
        if f.board then f.board:Layout() end
        -- Seeing the replies is reading them: the Now tab stops counting these replies (issue #311).
        -- Only on screen: the view is shared by both containers, and building the hidden one
        -- would otherwise mark replies read that nobody saw.
        if view == "inbox" and f:IsVisible() then RecruitScanner:MarkInboxRead() end

        if view == "results" then
            local allSelected = #fresh > 0
            for _, cand in ipairs(fresh) do
                if not self._selected[RecruitScanner:Addr(cand)] then allSelected = false; break end
            end
            f.selectAllCb.checkbox:SetChecked(allSelected)
            f.selectAllCb.checkbox:Enable()
        else
            f.selectAllCb.checkbox:SetChecked(false)
            f.selectAllCb.checkbox:Disable()
        end

        -- The rows are the last repaint's, refilled (memory audit): every tick of a box repaints the list, and
        -- each repaint made all its rows again.
        local child = f.child
        pool.Begin()
        local function text(key, size, col)
            return pool.Take(key, function() return UI:CreateText(child, "", size, col.r, col.g, col.b) end)
        end
        -- A quiet button at the row's right: "Don't whisper" on a result or a reply, "Remove" on the list (#686).
        local function rowAction(label, y, onClick)
            local b = pool.Take("rowAct", function() return GuildOS.Forms:SmallButton(child, "", "ghost") end)
            b.label:SetText(label)
            GuildOS.Forms:FitPill(b)
            b:SetHeight(24)
            b:SetPoint("TOPRIGHT", child, "TOPRIGHT", -4, -(y + 1))
            b:SetScript("OnClick", function() onClick(); GuildOS:SafeCall(refresh) end)
            return b
        end
        local function emptyLine(key, msg)
            local empty, reused = text(key, 11, C.silver)
            if not reused then empty:SetJustifyH("LEFT"); empty:SetWordWrap(true) end
            empty:SetText(msg)
            empty:SetPoint("TOPLEFT", 4, -4)
            empty:SetPoint("RIGHT", child, "RIGHT", -4, 0)
            return math.max(20, math.ceil(empty:GetStringHeight() or 0) + 8)
        end
        local now = GetServerTime()

        local y = 0
        if view == "results" or view == "contacted" then
            local list = (view == "results") and fresh or contacted
            for _, cand in ipairs(list) do
                local who = RecruitScanner:Addr(cand)   -- realm and all on retail (#184)
                local ty = y + 6   -- the row's text, level with its 24 px button
                if view == "results" then
                    local sel = pool.Take("select", function() return checkbox(child, "", 16) end)
                    sel:SetPoint("TOPLEFT", 4, -(y + 5))
                    sel.checkbox:SetChecked(self._selected[who] and true or false)
                    sel.checkbox.onChanged = function(_, checked)
                        if checked then self._selected[who] = true
                        else self._selected[who] = nil end
                        GuildOS:SafeCall(refresh) -- live-updates "N selected" + Whisper count
                    end
                end

                -- Every column below anchors TOPLEFT with the SAME explicit
                -- -y offset against the SAME parent (child). Chaining
                -- "LEFT"/"RIGHT" anchors across sibling frames of different
                -- heights would make WoW resolve conflicting vertical centers
                -- (e.g. a row element vs. the whole scroll child) — explicit
                -- -y on every column sidesteps that entirely. Offsets mirror
                -- the column header row above (HDR + this offset).
                -- A new one contacted before the cooldown: the zone stays, a quiet "· 41d" after the name, and the
                -- tooltip says when (#686 review).
                local at, by = nil, nil
                if RC then at, by = RC:Last(who) end
                local nameFS, reused = text("name", 11, C.text)
                if not reused then nameFS:SetWidth(200); nameFS:SetJustifyH("LEFT"); nameFS:SetWordWrap(false) end
                local nameText = who or "?"
                if view == "results" and at then
                    local s_ = C.silver
                    nameText = nameText .. string.format(" |cff%02x%02x%02x\194\183 %s|r", math.floor(s_.r * 255),
                        math.floor(s_.g * 255), math.floor(s_.b * 255), RC.Ago(at, now))
                    local hit = pool.Take("nameHit", function()
                        local h = CreateFrame("Frame", nil, child)
                        h:EnableMouse(true)
                        h:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
                        return h
                    end)
                    hit:SetSize(200, ROW_HEIGHT - 4)
                    hit:SetPoint("TOPLEFT", 30, -(y + 2))
                    local tip = string.format(L["last contact %s"], RC.Ago(at, now))
                        .. (by and (" \194\183 " .. (by:match("^([^-]+)") or by)) or "")
                    hit:SetScript("OnEnter", function(h)
                        if not GameTooltip then return end
                        GameTooltip:SetOwner(h, "ANCHOR_RIGHT")
                        GameTooltip:SetText(tip)
                        GameTooltip:Show()
                    end)
                end
                nameFS:SetText(nameText)
                nameFS:SetPoint("TOPLEFT", 30, -ty)

                local lvlFS
                lvlFS, reused = text("level", 11, C.textDim)
                if not reused then lvlFS:SetWidth(40) end
                lvlFS:SetText(tostring(cand.level or "?"))
                lvlFS:SetPoint("TOPLEFT", 240, -ty)

                local classLabel = LOCALIZED_CLASS_NAMES_MALE[cand.class] or cand.class or "?"
                local cc = RAID_CLASS_COLORS[cand.class]
                if onPaper and cc then
                    local r, g, b = Kit:ClassInk(cand.class)
                    cc = { r = r, g = g, b = b }
                end
                local classFS
                classFS, reused = text("class", 11, C.textDim)
                if not reused then classFS:SetWidth(110); classFS:SetJustifyH("LEFT") end
                classFS:SetText(classLabel)
                classFS:SetTextColor(cc and cc.r or C.textDim.r, cc and cc.g or C.textDim.g, cc and cc.b or C.textDim.b)
                classFS:SetPoint("TOPLEFT", 290, -ty)

                -- The zone, or (Contacted) when and by whom.
                local info = cand.zone or ""
                if view == "contacted" then
                    if at then
                        local ago = RC.Ago(at, now)
                        info = by and (ago .. " · " .. (by:match("^([^-]+)") or by)) or ago
                    else
                        info = L["this session"]
                    end
                end
                local zoneFS
                zoneFS, reused = text("zone", 11, C.silver)
                if not reused then zoneFS:SetJustifyH("LEFT"); zoneFS:SetWordWrap(false) end
                zoneFS:SetText(info)
                zoneFS:SetPoint("TOPLEFT", 410, -ty)
                zoneFS:SetPoint("TOPRIGHT", child, "TOPRIGHT", -120, -ty)

                if RC then rowAction(L["Don't whisper"], y, function() RC:SetBlocked(who, true) end) end
                y = y + ROW_HEIGHT
            end
            if #list == 0 then
                local none
                if view == "contacted" then none = L["Nobody here was contacted within the cooldown."]
                elseif #results > 0 then none = L["Everyone found was contacted within the cooldown: see Contacted."]
                elseif RecruitScanner:WhoMaybeBlocked() then
                    none = L["No candidates. The /who came back empty: on WoW: Forever it may be blocked on this client."]
                else none = L["No candidates."] end
                y = emptyLine(view == "contacted" and "noneContacted" or "noneFound", none)
            end
        elseif view == "blocked" then
            local list = RC and RC:Blocked() or {}
            for _, e in ipairs(list) do
                local nameFS, reused = text("bName", 11, C.text)
                if not reused then nameFS:SetWidth(220); nameFS:SetJustifyH("LEFT") end
                nameFS:SetText(e.name or "?")
                nameFS:SetPoint("TOPLEFT", 4, -(y + 6))
                local atFS = text("bAt", 11, C.silver)
                atFS:SetText(GuildOS:DateText(e.at or now))
                atFS:SetPoint("TOPLEFT", 240, -(y + 6))
                local byFS
                byFS, reused = text("bBy", 11, C.silver)
                if not reused then byFS:SetWidth(160); byFS:SetJustifyH("LEFT") end
                byFS:SetText(e.by and (e.by:match("^([^-]+)") or e.by) or "")
                byFS:SetPoint("TOPLEFT", 340, -(y + 6))
                local name = e.name
                rowAction(L["Remove"], y, function() RC:SetBlocked(name, false) end)
                y = y + ROW_HEIGHT
            end
            if #list == 0 then
                y = emptyLine("noneBlocked",
                    L["Nobody yet. Players who decline or ask you to stop go here: the scanner never offers them again. It is no ban."])
            end
        else -- replies
            local inbox = RecruitScanner:GetInbox()
            for _, entry in ipairs(inbox) do
                -- A name in the text colour: gold is the selection's (#371).
                local nameFS, reused = text("replyName", 11, C.text)
                if not reused then nameFS:SetWidth(88); nameFS:SetJustifyH("LEFT") end
                nameFS:SetText(entry.name or "?")
                nameFS:SetPoint("TOPLEFT", 4, -(y + 6))

                local blocked = RC and RC:IsBlocked(entry.name or "")
                local msgFS
                msgFS, reused = text("replyMsg", 11, C.text)
                if not reused then msgFS:SetJustifyH("LEFT"); msgFS:SetWordWrap(false) end
                msgFS:SetText(entry.msg or "")
                msgFS:SetPoint("TOPLEFT", 98, -(y + 6))
                msgFS:SetPoint("TOPRIGHT", child, "TOPRIGHT", RC and -170 or -54, -(y + 6))

                local tsFS = text("replyTime", 11, C.silver)
                tsFS:SetText(date("%H:%M", entry.ts or 0))
                tsFS:SetPoint("TOPRIGHT", child, "TOPRIGHT", RC and -120 or -4, -(y + 6))

                if RC then
                    local name = entry.name
                    if blocked then
                        rowAction(L["Remove"], y, function() RC:SetBlocked(name, false) end)
                    else
                        rowAction(L["Don't whisper"], y, function() RC:SetBlocked(name, true) end)
                    end
                end
                y = y + ROW_HEIGHT
            end
            if #inbox == 0 then
                y = emptyLine("noReplies", L["No replies yet."])
            end
        end
        pool.End()
        child:SetHeight(math.max(1, y))
    end

    container._scannerRefresh = refresh
    self._panels = self._panels or {}
    self._panels[#self._panels + 1] = container
    f:SetScript("OnShow", function()
        RecruitScanner:ResumeSweep()
        refresh()
    end)
    -- The panel closed: the sweep waits for it to open again (#467).
    if f.HookScript then f:HookScript("OnHide", function() RecruitScanner:PauseSweep() end) end
    refresh()
    return refresh
end

----------------------------------------------------------------------
-- Popup wrapper: chrome only (backdrop/title/close/drag). Content is
-- built by BuildInto() so the same widgets can be embedded elsewhere
-- (see UI/RosterFrame.lua's Recruitment > Scanner sub-tab).
----------------------------------------------------------------------
function RecruitScanner:Show()
    local UI = GuildOS.UI
    local C = GuildOS.Colors

    local f = self.frame
    if not f then
        f = CreateFrame("Frame", "GuildOSRecruitScannerFrame", UIParent, "BackdropTemplate")
        -- Wider/taller than the old popup: the new layout's filters bar
        -- (min/max level + class cycle + Scan + right-aligned "N found")
        -- needs the room, and the fixed-height header+footer chrome
        -- (~218px combined) needs a taller body to leave the scroll list
        -- a usable height.
        f:SetSize(760, 520)
        f:SetPoint("CENTER")
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = GuildOS.UI:Edge(f) })
        f:SetBackdropColor(0.058, 0.058, 0.075, 0.98)
        f:SetBackdropBorderColor(C.border.r, C.border.g, C.border.b, C.border.a)
        UI:StylePopup(f)
        f:SetFrameStrata("HIGH")
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", function(s) s:StartMoving() end)
        f:SetScript("OnDragStop", function(s) s:StopMovingOrSizing() end)

        local title = UI:CreateTitle(f, L["Recruit Scanner"], 15)
        title:SetPoint("TOPLEFT", 16, -14)
        local close = UI:CreateCloseButton(f)
        close:SetPoint("TOPRIGHT", -8, -8)
        close:SetScript("OnClick", function() f:Hide() end)

        -- BuildInto() lays its rows flush with the container's left edge, UI.GAP under its top
        -- and UI.GAP short of its right and bottom (#371), which is right for the RosterFrame
        -- sub-tab it was designed for but would run straight into this popup's edges and under
        -- its title if handed `f` directly. Give it its own body frame below the title/close row,
        -- inset like the title, the same idiom as RosterFrame's bar+sub-panel split.
        local body = CreateFrame("Frame", nil, f)
        body:SetPoint("TOPLEFT", 16, -36)
        body:SetPoint("BOTTOMRIGHT", -8, 8)
        self.frame = f
        self.body = body
    end

    local refresh = self:BuildInto(self.body)
    f:Show()
    GuildOS:SafeCall(refresh)
end

----------------------------------------------------------------------
-- Self-tests
----------------------------------------------------------------------
function RecruitScanner:_RegisterTests()
    if not GuildOS.SelfTest then return end
    local S = GuildOS.SelfTest
    S:Register("scanner.template", function()
        local s = RecruitScanner:_ExpandTemplate("Hi [player] ([level] [class])",
            { name = "Bob", level = 68, class = "MAGE" })
        if s ~= "Hi Bob (68 MAGE)" then return false, s end
        return true
    end)
    S:Register("scanner.candidate_ok", function()
        local f = { minLevel = 60, maxLevel = 70, classes = { MAGE = true } }
        local ok = RecruitScanner:_CandidateOK({ name = "Bob", level = 68, class = "MAGE", guilded = false }, f)
        if not ok then return false, "should pass" end
        return true
    end)
    S:Register("scanner.reject_guilded", function()
        if RecruitScanner:_CandidateOK({ name = "Bob", level = 68, class = "MAGE", guilded = true }, {}) then
            return false, "guilded must be rejected"
        end
        return true
    end)
    S:Register("scanner.reject_banned", function()
        local banned = function(n) return n == "Bob" end
        if RecruitScanner:_CandidateOK({ name = "Bob", level = 68, guilded = false }, {}, banned) then
            return false, "banned must be rejected"
        end
        return true
    end)
end
