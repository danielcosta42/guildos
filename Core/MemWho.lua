----------------------------------------------------------------------
-- Guild OS - Who allocates (/gos debug mem rate and /gos debug mem who, issue #501)
--
-- /gos debug mem rate says how fast Guild OS allocates as a whole (the client's own counter). This says where it
-- goes, by the file that runs: while the measurement window is open (and only then), every event and update
-- script of a frame Guild OS made (GuildOS.CountedCreateFrame keeps which file made each), every timer and ticker
-- started through Compat.After / Compat.NewTicker, every section /gos debug perf already times (GuildOS.Perf) and
-- the shared libraries' entry points run inside a wrapper that reads collectgarbage("count") before and after.
-- The wrappers go in at the start of the window and come out at its end: outside it nothing of this runs, but one
-- flag test per ticker call and per timed section.
--
-- What the numbers are: the rise of the Lua heap while that code ran, so a floor (a collection step inside a call
-- hides part of what it made). What the measurement itself makes (its wrappers, its rows, the stack it reads to
-- name a timer) is taken off whatever ran around it.
----------------------------------------------------------------------
local MemWho = { active = false }
GuildOS.MemWho = MemWho

local gc = collectgarbage
local function kb() return gc("count") end

-- The buckets, label -> { kb, n }: by file ("frames": scripts, timers, tickers), by timed section ("sections"),
-- and the shared libraries ("libs", any addon's calls).
MemWho.frames, MemWho.sections, MemWho.libs = {}, {}, {}
local overhead = 0   -- KB the measurement made so far this window

local function add(bucket, label, d)
    local row = bucket[label]
    if not row then
        local k0 = kb()
        row = { kb = 0, n = 0 }
        bucket[label] = row
        overhead = overhead + (kb() - k0)
    end
    row.n = row.n + 1
    if d > 0 then row.kb = row.kb + d end
end

-- What a wrapped call made: the heap's rise, less what the measurement made meanwhile.
local function finish(bucket, label, k0, o0, ...)
    add(bucket, label, (kb() - k0) - (overhead - o0))
    return ...
end

-- `fn`, measured into `bucket` under `label` while the window is open; as it was otherwise.
local function measured(bucket, label, fn)
    return function(...)
        if not MemWho.active then return fn(...) end
        return finish(bucket, label, kb(), overhead, fn(...))
    end
end
MemWho._Measured = measured

-- Which file called Compat.After / Compat.NewTicker ("Modules/GuildBank"), from the stack. `level` as
-- GuildOS._CallerLabel takes it: 1 is the function that asks.
local function callerOf(level)
    local f = GuildOS._CallerLabel
    return (f and f(level + 1)) or "?"
end

-- A one-shot timer started while the window is open: measured under "timer <file>". Outside it, `fn` itself.
function MemWho:WrapTimer(fn)
    if not self.active or type(fn) ~= "function" then return fn end
    local k0 = kb()
    local w = measured(self.frames, "timer " .. callerOf(3), fn)   -- 1 this, 2 Compat.After, 3 its caller
    overhead = overhead + (kb() - k0)
    return w
end

-- A ticker: named once, when it starts (a ticker lives long), and measured whenever a window is open. The bucket
-- is read at each call: a new window's is the one filled.
function MemWho:WrapTicker(fn)
    if type(fn) ~= "function" then return fn end
    local label = "ticker " .. callerOf(3)
    -- /gos debug spikes times it too, whenever its recorder is on (a ticker lives long: it is wrapped from the start).
    local S = GuildOS.Spikes
    if S and S.Timed then fn = S.Timed(label, fn) end
    return function(...)
        if not MemWho.active then return fn(...) end
        return finish(MemWho.frames, label, kb(), overhead, fn(...))
    end
end

----------------------------------------------------------------------
-- Timed sections (GuildOS.Perf:Start / :Stop): what each made, opened by its start's clock reading.
----------------------------------------------------------------------
local openK, openO = {}, {}
function MemWho:SectionStart(t)
    local k0 = kb()
    openK[t], openO[t] = k0, overhead
    overhead = overhead + (kb() - k0)
end

function MemWho:SectionStop(label, t)
    local k0 = openK[t]
    if not k0 then return end
    local o0 = openO[t]
    openK[t], openO[t] = nil, nil
    add(self.sections, label, (kb() - k0) - (overhead - o0))
end

----------------------------------------------------------------------
-- The window
----------------------------------------------------------------------
local SCRIPTS = { "OnEvent", "OnUpdate" }
local wrapped = {}   -- { frame, script, original, wrapper } of this window

local function wrapScripts(f, label, bucket)
    if type(f) ~= "table" or not f.GetScript or not f.SetScript then return end
    if f.IsForbidden and f:IsForbidden() then return end
    -- A protected frame's scripts are never touched (in combat the game refuses, and it would taint).
    if f.IsProtected and f:IsProtected() then return end
    for _, s in ipairs(SCRIPTS) do
        local ok, fn = pcall(f.GetScript, f, s)
        if ok and type(fn) == "function" then
            local w = measured(bucket, label .. " " .. s, fn)
            if pcall(f.SetScript, f, s, w) then wrapped[#wrapped + 1] = { f, s, fn, w } end
        end
    end
end

-- The shared libraries' entry points: their table fields, swapped for the window (any addon's call goes through).
local LIB_CALLS = {
    { lib = "GuildOS-LibDeflate", label = "LibDeflate", calls = { "DecompressDeflate", "CompressDeflate", "DecodeForWoWAddonChannel", "EncodeForWoWAddonChannel" } },
    { lib = "GuildOS-LibSerialize", calls = { "Serialize", "Deserialize" } },
}
local swapped = {}   -- { table, field, original, wrapper }

local function libOf(name)
    if not (LibStub and LibStub.GetLibrary) then return nil end
    return LibStub:GetLibrary(name, true)
end

function MemWho:_WrapAll()
    for f, label in pairs(GuildOS._FramesBy or {}) do
        wrapScripts(f, label or "?", self.frames)
    end
    -- The libraries' own frames: other addons' messages run through them too.
    local ace = libOf("AceComm-3.0")
    if ace and ace.frame then wrapScripts(ace.frame, "AceComm-3.0", self.libs) end
    local ctl = GuildOS.Compat.ChatThrottleFrame and GuildOS.Compat.ChatThrottleFrame()
    if ctl then wrapScripts(ctl, "ChatThrottleLib", self.libs) end
    for _, spec in ipairs(LIB_CALLS) do
        local lib = libOf(spec.lib)
        if type(lib) == "table" then
            for _, name in ipairs(spec.calls) do
                local fn = rawget(lib, name)
                if type(fn) == "function" then
                    local w = measured(self.libs, (spec.label or spec.lib) .. ":" .. name, fn)
                    lib[name] = w
                    swapped[#swapped + 1] = { lib, name, fn, w }
                end
            end
        end
    end
end

function MemWho:_UnwrapAll()
    for i = #wrapped, 1, -1 do
        local e = wrapped[i]
        local f, s = e[1], e[2]
        -- Put back only what is still ours: a script the frame changed meanwhile stays as the frame set it.
        local ok, cur = pcall(f.GetScript, f, s)
        if ok and cur == e[4] then pcall(f.SetScript, f, s, e[3]) end
        wrapped[i] = nil
    end
    for i = #swapped, 1, -1 do
        local e = swapped[i]
        if rawget(e[1], e[2]) == e[4] then e[1][e[2]] = e[3] end
        swapped[i] = nil
    end
end

-- How many scripts and library calls the open window wraps (tests).
function MemWho:WrappedCount() return #wrapped, #swapped end

-- Opens the window: empties the buckets and puts the wrappers in. False when one is open already.
function MemWho:Start()
    if self.active then return false end
    self.frames, self.sections, self.libs = {}, {}, {}
    for k in pairs(openK) do openK[k], openO[k] = nil, nil end
    overhead = 0
    self:_WrapAll()
    self.active = true
    self.startedAt = GetTime and GetTime() or 0
    return true
end

-- Closes it: the wrappers come out. Returns the seconds it was open (at least 1).
function MemWho:Stop()
    if not self.active then return 1 end
    self.active = false
    self:_UnwrapAll()
    return math.max(1, (GetTime and GetTime() or 0) - (self.startedAt or 0))
end

-- A bucket's rows, largest first, as { label, kbs (KB a second), n }.
function MemWho.Ranked(bucket, seconds)
    local list = {}
    for label, row in pairs(bucket or {}) do
        list[#list + 1] = { label = label, kbs = row.kb / seconds, n = row.n }
    end
    table.sort(list, function(a, b)
        if a.kbs ~= b.kbs then return a.kbs > b.kbs end
        return a.label < b.label
    end)
    return list
end

-- The sum of a bucket, KB a second.
function MemWho.Total(bucket, seconds)
    local sum = 0
    for _, row in pairs(bucket or {}) do sum = sum + row.kb end
    return sum / seconds
end

MemWho.SHOWN = 15        -- rows by file
MemWho.SHOWN_OTHER = 8   -- rows of the sections and of the libraries

-- What the window found, a line each to `emit`: by file, what none of them saw (from `totalKBs`, the client's
-- rate, when known), the timed sections and the shared libraries.
function MemWho:Report(seconds, totalKBs, emit, shown)
    local L = GuildOS.L
    shown = shown or self.SHOWN
    local rows = MemWho.Ranked(self.frames, seconds)
    if #rows == 0 then
        emit(L["Nothing Guild OS runs allocated while it was measured."])
    else
        emit(L["Where it went, KB/s (a floor: a garbage collection inside a call hides part of it):"])
        for i = 1, math.min(#rows, shown) do
            local r = rows[i]
            emit(string.format(L["  %s: %.1f KB/s (%d calls)"], r.label, r.kbs, r.n))
        end
    end
    if totalKBs then
        emit(string.format(L["Not seen by any of these: about %.1f KB/s (timers started outside Compat, hooks, chat filters, tooltips)."],
            math.max(0, totalKBs - MemWho.Total(self.frames, seconds))))
    end
    local sections = MemWho.Ranked(self.sections, seconds)
    if #sections > 0 then
        emit(L["Inside them, the sections /gos debug perf times:"])
        for i = 1, math.min(#sections, self.SHOWN_OTHER) do
            local r = sections[i]
            emit(string.format(L["  %s: %.1f KB/s (%d calls)"], r.label, r.kbs, r.n))
        end
    end
    local libs = MemWho.Ranked(self.libs, seconds)
    if #libs > 0 then
        emit(L["Shared libraries, any addon's calls (Guild OS's memory only where its copy is the one loaded):"])
        for i = 1, math.min(#libs, self.SHOWN_OTHER) do
            local r = libs[i]
            emit(string.format(L["  %s: %.1f KB/s (%d calls)"], r.label, r.kbs, r.n))
        end
    end
end
