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
-- Off until typed: nothing is wrapped, nothing is timed. On, a call costs two clock readings and a comparison; a new
-- slowest call costs a string. Not timed: timers started by C_Timer directly, and protected frames (never touched).
----------------------------------------------------------------------
local Spikes = { active = false, KEEP = 5, MIN_MS = 1 }
GuildOS.Spikes = Spikes

local L = GuildOS.L
local top = {}   -- { { ms, label, at } }, slowest first, at most KEEP

local clock = debugprofilestop   -- the client's milliseconds (Core/Core.lua's Perf reads it the same way)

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

-- The list, slowest first (tests).
function Spikes:Top() return top end

-- `fn` timed under `label` while the recorder is on; as it was otherwise.
local function finish(label, t0, arg, ...)
    Spikes:Note(label, clock() - t0, arg)
    return ...
end
function Spikes.Timed(label, fn)
    if type(fn) ~= "function" then return fn end
    return function(...)
        if not (Spikes.active and clock) then return fn(...) end
        return finish(label, clock(), nil, fn(...))
    end
end

-- An OnEvent script: named by its file and the event.
local function eventLabel(arg) return arg[1] .. " " .. tostring(arg[2]) end
local function timedEvent(file, fn)
    local arg = { file, nil }
    return function(self, event, ...)
        if not (Spikes.active and clock) then return fn(self, event, ...) end
        arg[2] = event
        return finish(eventLabel, clock(), arg, fn(self, event, ...))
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

-- Turns it on (true when it was off): the frames Guild OS made so far are watched, and those made from now on.
function Spikes:Start()
    if self.active then return false end
    if not clock then return false end
    self.active = true
    self.startedAt = GetTime and GetTime() or 0
    for f, file in pairs(GuildOS._FramesBy or {}) do self:_Watch(f, file or "?") end
    return true
end

function Spikes:Stop() self.active = false end
function Spikes:Reset() for k in pairs(top) do top[k] = nil end end

-- A frame just made by CountedCreateFrame (Core/Core.lua): watched while the recorder is on.
function Spikes:OnFrameMade(f, file)
    if self.active then self:_Watch(f, file) end
end

-- /gos debug spikes [off | reset]
function Spikes:Command(arg)
    arg = arg and arg:lower() or ""
    if arg == "off" then
        self:Stop()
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
