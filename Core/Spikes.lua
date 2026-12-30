----------------------------------------------------------------------
-- Guild OS - The spike recorder (/gos debug spikes, the 2.15.1 reload spike)
--
-- An addon profiler names GuildOS for a frame of a second and says nothing of what ran in it. Typed once, this
-- times every event and update script of a frame Guild OS made (GuildOS.CountedCreateFrame keeps which file made
-- each), every timer started through Compat.After and every ticker started through Compat.NewTicker, with
-- debugprofilestop around each call, and keeps the five slowest (what, how many ms, when) for this session. Typed
-- again it prints them, with the login's own steps (/gos debug perf's "boot" rows, always kept) and how long the last
-- logout or /reload took to write the companion export (CompanionExport, always kept: no addon runs after it).
--
-- Off until typed: nothing is wrapped, nothing is timed. On, a call costs two clock readings, two heap readings and a
-- comparison; a new slowest call costs a string. Not timed: protected frames (never touched).
--
-- The /reload itself (2.16.0-perf3): an addon profiler's one frame of seconds at a /reload is the loading screen's,
-- which runs the files, the SavedVariables, ADDON_LOADED, PLAYER_LOGIN and PLAYER_ENTERING_WORLD of every addon in one
-- go, and the recorder, typed in the session before, was off again after it. Now, once typed, it stays armed for the
-- next loads (GuildOSDB.__spikesArm, until /gos debug spikes off): it starts at ADDON_LOADED, so every handler, timer
-- (the C_Timer every GuildOS file takes from GuildOS.Timer, Core/Core.lua) and OnUpdate of the load is timed, and for
-- WATCH_SECONDS it notes each frame longer than LONG_MS (how long, how much of it was GuildOS's own timed calls, what
-- the Lua heap did). The heap (collectgarbage("count"), every addon's) is read at each step of the load, always: a
-- drop between two readings is a garbage collection, which the client charges to whoever allocated when it ran.
----------------------------------------------------------------------
local Spikes = { active = false, KEEP = 5, MIN_MS = 1, LONG_MS = 250, WATCH_SECONDS = 60, MIN_KB = 256,
    total = 0 }   -- total: ms of the timed calls so far (Settings > Performance, on a client with no addon meter)
GuildOS.Spikes = Spikes

local L = GuildOS.L
local top = {}   -- { { ms, label, at } }, slowest first, at most KEEP
local allocTop = {}   -- { { kb, label, at } }, the calls that allocated the most, at most KEEP
local longFrames = {} -- { { ms, own, kb, at } }, the longest frames while watching, at most 3
local marks = {}      -- { { label, ms, kb } }: the load's steps, in order (always kept)
local own = 0         -- ms of GuildOS's timed calls since the watcher's last frame

local clock = debugprofilestop   -- the client's milliseconds (Core/Core.lua's Perf reads it the same way)
local heap = collectgarbage      -- heap("count"): the Lua heap in KB, every addon's

-- A step of the load: when (the client's ms) and how big the Lua heap was. Kept whatever the recorder does.
function Spikes:Mark(label, ms, kb)
    if #marks >= 16 then return end
    marks[#marks + 1] = { label, ms or (clock and clock()), kb or (heap and heap("count")) }
end
function Spikes:Marks() return marks end

-- A call of `ms` under `label` (a string, or a function that makes it: only a call that makes the list pays for it).
function Spikes:Note(label, ms, arg)
    if ms < self.MIN_MS then return end
    local n = #top
    if n >= self.KEEP and ms <= top[n][1] then return end
    if type(label) == "function" then label = label(arg) end
    local row = { ms, tostring(label), GetTime and GetTime() or 0 }
    local i = n + 1
    while i > 1 and top[i - 1][1] < ms do top[i] = top[i - 1]; i = i - 1 end
    top[i] = row
    for k = self.KEEP + 1, #top do top[k] = nil end
end

-- A call that allocated `kb` (the heap grew by that much over it; a collection inside it hides part, never adds).
function Spikes:NoteAlloc(label, kb, arg)
    if kb < self.MIN_KB then return end
    local n = #allocTop
    if n >= self.KEEP and kb <= allocTop[n][1] then return end
    if type(label) == "function" then label = label(arg) end
    local row = { kb, tostring(label), GetTime and GetTime() or 0 }
    local i = n + 1
    while i > 1 and allocTop[i - 1][1] < kb do allocTop[i] = allocTop[i - 1]; i = i - 1 end
    allocTop[i] = row
    for k = self.KEEP + 1, #allocTop do allocTop[k] = nil end
end

-- The lists, slowest (or most allocating) first (tests).
function Spikes:Top() return top end
function Spikes:AllocTop() return allocTop end
function Spikes:LongFrames() return longFrames end

-- The label of the timed call running now (a string, or a function of `currentArg`), for a timer it starts by a tail
-- call (`return C_Timer.After(0, step)`): Lua drops the caller's frame, and the stack names this file instead.
local current, currentArg
function Spikes:Running()
    if type(current) == "function" then return current(currentArg) end
    return current
end
-- The file at stack `level` of the caller (GuildOS._CallerLabel's), or the running timed call's when that is this file.
function Spikes:Caller(level)
    local who, at
    if GuildOS._CallerLabel then who, at = GuildOS._CallerLabel((level or 1) + 1) end
    if who == "Core/Spikes" or who == nil then
        local run = self:Running()
        if run then return (run:gsub("^timer ", ""):gsub("^ticker ", "")) end
    end
    if not who then return "?" end
    return at and (who .. ":" .. at) or who   -- the line too: a file starts dozens of timers (#764)
end

-- `fn` timed under `label` while the recorder is on; as it was otherwise.
local function finish(label, t0, kb0, arg, prev, prevArg, ...)
    current, currentArg = prev, prevArg
    local ms = clock() - t0
    own = own + ms
    if prev == nil then Spikes.total = Spikes.total + ms end   -- the outermost call only: its inner ones are in it
    Spikes:Note(label, ms, arg)
    if kb0 then Spikes:NoteAlloc(label, heap("count") - kb0, arg) end
    return ...
end
local function heapNow() return heap and heap("count") or nil end
function Spikes.Timed(label, fn)
    if type(fn) ~= "function" then return fn end
    return function(...)
        if not (Spikes.active and clock) then return fn(...) end
        local prev, prevArg = current, currentArg
        current, currentArg = label, nil
        return finish(label, clock(), heapNow(), nil, prev, prevArg, fn(...))
    end
end

-- An OnEvent script: named by its file and the event.
local function eventLabel(arg) return arg[1] .. " " .. tostring(arg[2]) end
local function timedEvent(file, fn)
    local arg = { file, nil }
    return function(self, event, ...)
        if not (Spikes.active and clock) then return fn(self, event, ...) end
        arg[2] = event
        local prev, prevArg = current, currentArg
        current, currentArg = eventLabel, arg
        return finish(eventLabel, clock(), heapNow(), arg, prev, prevArg, fn(self, event, ...))
    end
end

local SCRIPTS = { OnEvent = true, OnUpdate = true }
local wrappedFn = setmetatable({}, { __mode = "k" })   -- the wrappers this file made
local hooked = setmetatable({}, { __mode = "k" })      -- frames whose SetScript is watched

local function wrapFor(file, script, fn)
    if type(fn) ~= "function" or wrappedFn[fn] then return fn end
    local w = script == "OnEvent" and timedEvent(file, fn) or Spikes.Timed(file .. " " .. script, fn)
    wrappedFn[w] = true
    return w
end

-- A frame's OnEvent and OnUpdate, now and whenever it sets them again. Protected or forbidden frames are left alone.
function Spikes:_Watch(f, file)
    if type(f) ~= "table" or hooked[f] or not (f.GetScript and f.SetScript) then return end
    if f.IsForbidden and f:IsForbidden() then return end
    if f.IsProtected and f:IsProtected() then return end
    hooked[f] = true
    file = file or "?"
    for script in pairs(SCRIPTS) do
        local ok, fn = pcall(f.GetScript, f, script)
        if ok and type(fn) == "function" and not wrappedFn[fn] then pcall(f.SetScript, f, script, wrapFor(file, script, fn)) end
    end
    local set = f.SetScript
    f.SetScript = function(self, script, fn, ...)
        if SCRIPTS[script] then fn = wrapFor(file, script, fn) end
        return set(self, script, fn, ...)
    end
end

-- The frame watcher (a load's first WATCH_SECONDS only): each frame over LONG_MS, with GuildOS's own timed ms in it and
-- the heap's change. Its first frame is the one after the loading screen: from ADDON_LOADED to it, every addon's load.
local watcher
local function noteFrame(ms, ownMs, kb)
    local n = #longFrames
    if n >= 3 and ms <= longFrames[n][1] then return end
    local row = { ms, ownMs, kb, GetTime and GetTime() or 0 }
    local i = n + 1
    while i > 1 and longFrames[i - 1][1] < ms do longFrames[i] = longFrames[i - 1]; i = i - 1 end
    longFrames[i] = row
    for k = 4, #longFrames do longFrames[k] = nil end
end
local function watchStep(self)
    local now, kb = clock(), heapNow()
    local w = self.spikes
    if not w.first then
        w.first = true
        Spikes:Mark("first frame drawn", now, kb)
    elseif now - w.last > Spikes.LONG_MS then
        noteFrame(now - w.last, own, kb and w.kb and (kb - w.kb) or 0)
    end
    w.last, w.kb, own = now, kb, 0
    if now - w.started > Spikes.WATCH_SECONDS * 1000 or not Spikes.active then
        self:SetScript("OnUpdate", nil)
        self:Hide()
    end
end
function Spikes:Watch()
    local make = _G.CreateFrame
    if not (clock and make) then return end
    -- The game's CreateFrame, not GuildOS's counted one: the recorder never times itself.
    watcher = watcher or make("Frame")
    watcher.spikes = { started = clock(), last = clock(), kb = heapNow() }
    watcher:SetScript("OnUpdate", watchStep)
    watcher:Show()
end

-- Turns it on (true when it was off): the frames Guild OS made so far are watched, and those made from now on.
-- `atLoad`: armed from the session before (ADDON_LOADED), so the load's frames are watched too.
function Spikes:Start(atLoad)
    if self.active then return false end
    if not clock then return false end
    self.active = true
    self.startedAt = GetTime and GetTime() or 0
    self.atLoad = atLoad and true or nil
    for f, file in pairs(GuildOS._FramesBy or {}) do self:_Watch(f, file or "?") end
    if atLoad then self:Watch() end
    return true
end

function Spikes:Stop() self.active = false end
function Spikes:Reset()
    for k in pairs(top) do top[k] = nil end
    for k in pairs(allocTop) do allocTop[k] = nil end
    for k in pairs(longFrames) do longFrames[k] = nil end
end

-- Settings > Performance's switch: on now and armed for the next loads, or off, as the command does. False when this
-- client has no clock for it.
function Spikes:SetOn(on)
    if on then
        if not self.active and not self:Start() then return false end
    else
        self:Stop()
    end
    if type(GuildOSDB) == "table" then GuildOSDB.__spikesArm = on and true or nil end
    return true
end
-- What the timed calls took so far. Asked from the page's own frame, which is never inside one: a call that raised
-- left its label behind, and the calls after it would pass for inner ones.
function Spikes:Total()
    current, currentArg = nil, nil
    return self.total
end
function Spikes:Available() return clock ~= nil end

-- ADDON_LOADED (Core/Core.lua): the SavedVariables are read; armed by the session before, it starts now.
function Spikes:OnAddonLoaded()
    if type(GuildOSDB) == "table" and GuildOSDB.__spikesArm then self:Start(true) end
end

-- A frame just made by CountedCreateFrame (Core/Core.lua): watched while the recorder is on.
function Spikes:OnFrameMade(f, file)
    if self.active then self:_Watch(f, file) end
end

-- /gos debug spikes [off | reset]
function Spikes:Command(arg)
    arg = arg and arg:lower() or ""
    if arg == "off" then
        self:Stop()
        if type(GuildOSDB) == "table" then GuildOSDB.__spikesArm = nil end
        GuildOS:Print(L["Spike recorder off."])
        return
    elseif arg == "reset" then
        self:Reset()
    end
    if not self.active then
        if not self:Start() then
            GuildOS:Print(L["The game does not give this client a precise clock: no spike recorder here."])
            return
        end
        GuildOS:Print(L["Spike recorder on for this session: type /gos debug spikes again to see GuildOS's 5 slowest calls."])
        -- And for the next loads, from ADDON_LOADED: a /reload's own frame is what the profilers name.
        if type(GuildOSDB) == "table" then GuildOSDB.__spikesArm = true end
        GuildOS:Print("  It also starts at the next /reload or login (the load's frame), until /gos debug spikes off.")
        return
    end
    self:Print()
end

function Spikes:Lines()
    local out = { L["GuildOS's slowest calls since the recorder started (ms, what, seconds ago):"] }
    local now = GetTime and GetTime() or 0
    if #top == 0 then out[#out + 1] = L["Nothing over 1 ms yet."] end
    for _, r in ipairs(top) do out[#out + 1] = string.format("  %.1f  %s  (%ds)", r[1], r[2], math.floor(now - r[3])) end
    -- The login's steps (always kept) and the last logout's export (no addon runs after it, so it is saved).
    local boot = GuildOS.Perf and GuildOS.Perf.BootRows and GuildOS.Perf:BootRows() or {}
    for _, b in ipairs(boot) do out[#out + 1] = string.format("  %.1f  %s", b.ms, b.label) end
    -- The load, step by step: ms since the first of GuildOS's files, and the Lua heap (every addon's): a drop is a
    -- garbage collection, charged by the client to whoever allocated when it ran.
    if #marks > 1 then
        local parts = {}
        for i = 2, #marks do
            local m, p = marks[i], marks[i - 1]
            local ms = (m[2] and p[2]) and (m[2] - p[2]) or 0
            local kb = (m[3] and p[3]) and (m[3] - p[3]) or 0
            parts[#parts + 1] = string.format("%s %.0f ms %s%.1f MB", m[1], ms, kb < 0 and "GC " or "+", kb / 1024)
        end
        out[#out + 1] = string.format("  load (Lua heap %.0f MB at the start): ", (marks[1][3] or 0) / 1024)
            .. table.concat(parts, "; ")
    end
    for _, r in ipairs(allocTop) do
        out[#out + 1] = string.format("  %.0f KB allocated  %s  (%ds)", r[1], r[2], math.floor(now - r[3]))
    end
    for _, r in ipairs(longFrames) do
        out[#out + 1] = string.format("  long frame %.0f ms: GuildOS's timed calls %.0f ms, heap %+.1f MB  (%ds)",
            r[1], r[2], r[3] / 1024, math.floor(now - r[4]))
    end
    if self.atLoad then out[#out + 1] = "  (armed since the load: /gos debug spikes off to stop)" end
    local last = type(GuildOSDB) == "table" and tonumber(GuildOSDB.__lastLogoutMs)
    if last then
        -- Which way it went (CompanionExport's writer): reused (a finished warm-up's string), kept (the last
        -- session's), none, pack (a member's own); "full" only from a version that built at logout.
        local path = type(GuildOSDB.__lastLogoutPath) == "string" and GuildOSDB.__lastLogoutPath or "full"
        out[#out + 1] = string.format(L["Last logout or /reload: the companion export took %.0f ms."], last) .. " [" .. path .. "]"
    end
    return out
end

function Spikes:Print()
    for _, line in ipairs(self:Lines()) do GuildOS:Print(line) end
end
