----------------------------------------------------------------------
-- Guild OS - Settings › Performance (issue #753, specs/performance-page)
--
-- What /gos debug spikes and /gos debug perf print, on a page anybody can read and copy: what GuildOS costs a
-- frame right now (the game's own addon meter), the last minute as bars (the slowest frame of each second), the
-- slowest calls the recorder kept (Core/Spikes.lua) and one report to paste in a bug report.
--
-- It measures only while it is on screen: one frame's OnUpdate, which the game does not run on a hidden page. That
-- frame is the game's, not a counted one, so the recorder never times this page. Drawn once a second, creating
-- nothing. The memory is read when the page opens, not on the clock: the game walks every addon to answer.
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local UI = GuildOS.UI
local L = GuildOS.L
local Compat = GuildOS.Compat
local Kit = rawget(GuildOS, "Kit")
local C = Kit and Kit.PAPER or GuildOS.Colors

local Panel = { SECONDS = 60, WARN_MS = 5, BAD_MS = 15 }
UI.PerfPanel = Panel

local DISCORD = "https://discord.gg/8XA6gmNjja"
local ADDON = GuildOS.ADDON_NAME or "GuildOS"
local GRAPH_H, BAR_GAP = 72, 2
local SCALES = { 5, 10, 20, 50, 100, 250, 500, 1000 }   -- the graph's top, ms: the first that holds the worst bar

local function text(parent, size, color, role)
    local f = UI:CreateText(parent, "", size, color.r, color.g, color.b)
    if role then
        GuildOS:ApplyFont(f, size, role)
        f:SetTextColor(color.r, color.g, color.b)
    end
    f:SetJustifyH("LEFT")
    f:SetWordWrap(false)
    return f
end

-- 0.34, 12.3, 262: as many decimals as the size deserves.
local function msText(ms)
    if not ms then return "-" end
    return string.format(ms < 1 and "%.2f ms" or ms < 100 and "%.1f ms" or "%.0f ms", ms)
end

local function agoText(seconds)
    seconds = math.max(0, math.floor(seconds))
    if seconds < 60 then return string.format(L["%d s ago"], seconds) end
    return string.format(L["%d min ago"], math.floor(seconds / 60))
end

local function inkFor(ms)
    return ms >= Panel.BAD_MS and C.danger or ms >= Panel.WARN_MS and C.warn or C.ok
end

----------------------------------------------------------------------
-- The last minute: the slowest frame of each second, oldest first, at most SECONDS.
----------------------------------------------------------------------
local minute = {}
local worstNow, sinceDraw, lastTotal, seen = 0, 0, nil, false

function Panel:Minute() return minute end
local function clearMinute()
    for i = #minute, 1, -1 do minute[i] = nil end
    worstNow, sinceDraw, lastTotal, seen = 0, 0, nil, false
end

-- What GuildOS took in the last frame: the game's meter; on a client without one, what the recorder timed since the
-- last look. Nil with neither.
local function lastFrameMs()
    local ms = Compat.AddOnMetric(ADDON, "LastTime")
    if ms then return ms end
    local S = GuildOS.Spikes
    if not (S and S.active) then
        lastTotal = nil
        return nil
    end
    local was = lastTotal
    lastTotal = S:Total()
    return was and math.max(0, lastTotal - was) or 0
end

local function worstOfMinute()
    local worst = 0
    for i = 1, #minute do if minute[i] > worst then worst = minute[i] end end
    return worst
end

local function sample(self, elapsed)
    local ms = lastFrameMs()
    if ms then
        seen = true
        if ms > worstNow then worstNow = ms end
    end
    sinceDraw = sinceDraw + (elapsed or 0)
    if sinceDraw < 1 then return end
    sinceDraw = 0
    if seen then
        if #minute >= Panel.SECONDS then table.remove(minute, 1) end
        minute[#minute + 1] = worstNow
    end
    worstNow, seen = 0, false
    self.draw()
end

----------------------------------------------------------------------
-- The report: plain text, in the order somebody reading it asks.
----------------------------------------------------------------------
local OVER = { { 5, "CountTimeOver5Ms" }, { 10, "CountTimeOver10Ms" }, { 50, "CountTimeOver50Ms" },
               { 100, "CountTimeOver100Ms" }, { 500, "CountTimeOver500Ms" } }

-- "over 5 ms: 171   over 10 ms: 105 ...", or nil on a client that does not count them.
local function slowFrames(from, to)
    local parts = {}
    for i = from or 1, to or #OVER do
        local n = Compat.AddOnMetric(ADDON, OVER[i][2])
        if n then parts[#parts + 1] = string.format(L["over %d ms: %d"], OVER[i][1], n) end
    end
    return #parts > 0 and table.concat(parts, "   ") or nil
end

function Panel:Report()
    local out = {}
    local function add(line) out[#out + 1] = (tostring(line):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    -- Each line on its own: one the client refuses to answer is left out, the others still go.
    local function try(fn)
        local ok, line = pcall(fn)
        if ok and line then add(line) end
    end
    add("GuildOS performance report")
    try(function() return UI.CopyDetails and UI.CopyDetails() end)
    try(function()
        local inside, kind = false, nil
        if IsInInstance then inside, kind = IsInInstance() end
        return string.format("Now: %.0f fps, %s, group of %d, guild of %d, in combat: %s",
            GetFramerate and GetFramerate() or 0, inside and tostring(kind) or "outside an instance",
            GetNumGroupMembers and GetNumGroupMembers() or 0, GetNumGuildMembers and GetNumGuildMembers() or 0,
            InCombatLockdown and InCombatLockdown() and "yes" or "no")
    end)
    try(function()
        local kb = Compat.AddonMemoryKB()
        return kb and string.format("Memory: %.1f MB", kb / 1024)
    end)
    try(function()
        local s = slowFrames()
        return s and "Slow frames since login: " .. s
    end)
    if #minute > 0 then
        local v = {}
        for i, ms in ipairs(minute) do v[i] = string.format("%.1f", ms) end
        add("Slowest frame of each second with this page open, oldest first (ms): " .. table.concat(v, " "))
    end
    local S = GuildOS.Spikes
    if S then
        add("")
        add("Recorder: " .. (S.active and "on" or "off"))
        for _, line in ipairs(S:Lines()) do add(line) end
    end
    if GuildOS.Perf then
        add("")
        for _, line in ipairs(GuildOS.Perf:Lines()) do add(line) end
    end
    return table.concat(out, "\n")
end

----------------------------------------------------------------------
-- The page's own rows
----------------------------------------------------------------------
-- Four figures side by side, two by two on a narrow page: the number, then what it is.
-- `meter`: false on a client without the game's, where only the memory has a number to show.
local function buildTiles(F, meter)
    local holder = CreateFrame("Frame", nil, F.content)
    holder:SetSize(1, 44)
    local tiles = {}
    for i, label in ipairs({ L["a frame, right now"], L["a frame, on average"],
                             L["slowest frame since login"], L["memory, as the page opened"] }) do
        local t = CreateFrame("Frame", nil, holder)
        t:SetSize(1, 44)
        t.value = text(t, 20, C.text, "tableNum")
        t.value:SetPoint("TOPLEFT", 0, 0)
        t.label = text(t, 11, C.textSoft)
        t.label:SetPoint("TOPLEFT", 0, -26)
        t.label:SetText(label)
        tiles[i] = t
        t:SetShown(meter or i == 4)
    end
    F:Row(holder, { wide = true, gap = 4, place = function(_, w)
        local cols = (w >= 760 or not meter) and 4 or 2
        local cw = math.floor((w - (cols - 1) * 12) / cols)
        for i, t in ipairs(tiles) do
            local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", holder, "TOPLEFT", meter and col * (cw + 12) or 0, -row * 52)
            local tw = meter and cw or w
            t:SetWidth(tw)
            t.value:SetWidth(tw)
            t.label:SetWidth(tw)
        end
        local h = cols == 4 and 44 or 96
        holder:SetHeight(h)
        return h
    end })
    return tiles
end

-- The last minute: a bar a second, the newest at the right, on a line. Its height and the words above say what the
-- colour says.
local function buildGraph(F)
    local g = CreateFrame("Frame", nil, F.content)
    g:SetSize(1, GRAPH_H + 40)
    g.title = text(g, 12, C.text)
    g.title:SetPoint("TOPLEFT", 0, 0)
    g.scale = text(g, 11, C.textSoft, "tableNum")
    g.scale:SetPoint("TOPRIGHT", 0, 0)
    g.scale:SetJustifyH("RIGHT")
    g.title:SetPoint("RIGHT", g.scale, "LEFT", -8, 0)
    local function line(y)
        local t = g:CreateTexture(nil, "BORDER")
        t:SetColorTexture(C.line.r, C.line.g, C.line.b, 0.8)
        t:SetHeight(1)
        t:SetPoint("TOPLEFT", 0, y)
        t:SetPoint("TOPRIGHT", 0, y)
    end
    line(-19)
    line(-20 - GRAPH_H)
    g.from = text(g, 11, C.textSoft)
    g.from:SetPoint("BOTTOMLEFT", 0, 0)
    g.from:SetText(L["a minute ago"])
    g.to = text(g, 11, C.textSoft)
    g.to:SetPoint("BOTTOMRIGHT", 0, 0)
    g.to:SetJustifyH("RIGHT")
    g.to:SetText(L["now"])
    g.bars = {}
    for i = 1, Panel.SECONDS do g.bars[i] = g:CreateTexture(nil, "ARTWORK") end
    function g:Draw()
        local w = tonumber(self.graphW) or 0
        if w < 1 then return end
        local n, worst = #minute, worstOfMinute()
        local top = SCALES[#SCALES]
        for _, s in ipairs(SCALES) do
            if worst <= s then
                top = s
                break
            end
        end
        self.scale:SetText(top .. " ms")
        self.title:SetText(n > 0 and string.format(L["Last minute: slowest frame %s"], msText(worst))
            or self.idle and self.idle() and L["Nothing recorded yet."] or L["Measuring..."])
        local step = w / Panel.SECONDS
        for i, bar in ipairs(self.bars) do
            local ms = minute[n - (Panel.SECONDS - i)]
            bar:SetShown(ms ~= nil)
            if ms then
                local c = inkFor(ms)
                bar:SetColorTexture(c.r, c.g, c.b, 1)
                bar:SetSize(math.max(1, step - BAR_GAP), math.max(1, math.min(1, ms / top) * GRAPH_H))
                bar:ClearAllPoints()
                bar:SetPoint("BOTTOMLEFT", self, "TOPLEFT", (i - 1) * step, -20 - GRAPH_H)
            end
        end
    end
    F:Row(g, { wide = true, gap = 12, place = function(_, w)
        g.graphW = w
        g:Draw()
        return GRAPH_H + 40
    end })
    return g
end

-- The slowest calls: how long, what ran, how long ago. The words when there is none stand in the first line, so the
-- card keeps its height.
local function buildSpikes(F)
    local S = GuildOS.Spikes
    local holder = CreateFrame("Frame", nil, F.content)
    local rowH, keep = 20, S.KEEP
    holder:SetSize(1, rowH * keep)
    holder.rows = {}
    for i = 1, keep do
        local r = CreateFrame("Frame", nil, holder)
        r:SetHeight(rowH)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * rowH)
        r:SetPoint("TOPRIGHT", 0, -(i - 1) * rowH)
        r.ms = text(r, 12, C.text, "tableNum")
        r.ms:SetPoint("LEFT", 0, 0)
        r.ms:SetWidth(62)
        r.ms:SetJustifyH("RIGHT")
        r.ago = text(r, 11, C.textSoft)
        r.ago:SetPoint("RIGHT", 0, 0)
        r.ago:SetJustifyH("RIGHT")
        r.what = text(r, 12, C.text)
        r.what:SetPoint("LEFT", r.ms, "RIGHT", 12, 0)
        r.what:SetPoint("RIGHT", r.ago, "LEFT", -8, 0)
        holder.rows[i] = r
    end
    holder.empty = text(holder, 12, C.textSoft)
    holder.empty:SetPoint("TOPLEFT", 0, -3)
    holder.empty:SetPoint("RIGHT", 0, 0)
    function holder:Draw()
        local top = S:Top()
        local now = GetTime and GetTime() or 0
        for i, r in ipairs(self.rows) do
            local row = top[i]
            r:SetShown(row ~= nil)
            if row then
                local c = inkFor(row[1])
                r.ms:SetText(msText(row[1]))
                r.ms:SetTextColor(c.r, c.g, c.b)
                r.what:SetText(row[2])
                r.ago:SetText(agoText(now - row[3]))
            end
        end
        self.empty:SetText(#top > 0 and "" or S.active and L["Nothing over 1 ms yet."] or L["Nothing recorded yet."])
    end
    F:Row(holder, { wide = true, gap = 10, h = rowH * keep })
    return holder
end

function Panel:Build(F)
    local S = GuildOS.Spikes
    local recordLabel = L["Record GuildOS's slowest calls"]   -- the steps and the note name the box as it reads

    F:Section(L["Usage now"], nil, { span = true })
    local meter = Compat.AddOnMetric(ADDON, "LastTime") ~= nil
    local tiles = buildTiles(F, meter)
    local graph = buildGraph(F)
    F:Note(string.format(L["Only GuildOS's own time. Each bar is the slowest frame of one second. Under %d ms is normal; one over %d ms can make the game skip a frame."],
        self.WARN_MS, self.BAD_MS), { gap = 8 })
    graph.idle = function() return not meter and not (S and S.active) end   -- nothing to measure with
    if meter then
        F:Value(L["Slow frames since login"], function() return slowFrames(2, 4) or "-" end)
    else
        F:Note(string.format(L["This client has no addon meter: the bars show what GuildOS times while '%s' is ticked."], recordLabel))
    end

    -- Before the spikes: in one column it stays inside the window as it opens.
    F:Section(L["Report a problem"])
    F:Note(string.format(L["1. Tick '%s'."], recordLabel))
    F:Note(L["2. Play until the game stutters."])
    F:Note(L["3. Come back here, copy the report and paste it in our Discord."])
    local copy = F:Buttons({
        { L["Copy the report"], function() GuildOS:ShowExportPopup(L["Performance report"], Panel:Report()) end,
          w = 170, variant = "primary" },
        { "Discord", function() GuildOS:ShowExportPopup("Discord", DISCORD) end, w = 110 },
    }, { gap = 10 })[1]
    F:Note(L["It holds your version, language, group and guild size and these numbers. No names, no chat."], { gap = 8 })

    F:Section(L["Biggest spikes"])
    local spikes, reset
    if S and S:Available() then
        F:Check(recordLabel,
            L["It costs next to nothing and stays on, from the next login too, until you turn it off."],
            function() return S.active end,
            function(checked) S:SetOn(checked) end)
        spikes = buildSpikes(F)
        F:Note(L["The names are GuildOS's own parts: they are for us to read."], { gap = 6 })
        reset = F:Buttons({ { L["Clear the list"], function()
            S:Reset()
            clearMinute()
            F:Refresh()
        end, w = 130 } }, { gap = 10 })[1]
        UI:AddTooltip(reset, L["Clear the list"], { L["Clears the spikes and the last minute, to measure one thing alone."] })
    else
        F:Note(L["The game does not give this client a precise clock: no spike recorder here."])
    end

    F:Section(L["Last login"])
    for _, step in ipairs({ { "boot files", L["Loading GuildOS"] }, { "boot SavedVariables", L["Reading the saved data"] },
                            { "boot PLAYER_LOGIN", L["At login"] },
                            { "boot PLAYER_ENTERING_WORLD", L["Entering the world"] } }) do
        F:Value(step[2], function()
            local boot = GuildOS.State.perf and GuildOS.State.perf.boot
            local row = boot and boot[step[1]]
            return msText(row and tonumber(row.max))
        end, { numeric = true })
    end

    -- The page's clock: the game's own frame, on the graph so it stops with the page.
    local clock = _G.CreateFrame("Frame", nil, graph)
    clock:SetSize(1, 1)
    clock:SetPoint("TOPLEFT", 0, 0)
    local function draw()
        local cpu = Compat.AddOnCPU(ADDON)
        tiles[1].value:SetText(msText(cpu and cpu.recent))
        tiles[2].value:SetText(msText(cpu and cpu.session))
        tiles[3].value:SetText(msText(cpu and cpu.peak))
        graph:Draw()
        if spikes then spikes:Draw() end
        if reset then
            if #minute > 0 or #S:Top() > 0 then reset:Enable() else reset:Disable() end
        end
    end
    clock.draw = draw
    clock:SetScript("OnUpdate", sample)
    -- Closed and opened again, the bars start over: the minute they showed is gone.
    clock:SetScript("OnHide", clearMinute)
    F:Sync(function()
        local kb = Compat.AddonMemoryKB()
        tiles[4].value:SetText(kb and string.format("%.1f MB", kb / 1024) or "-")
        draw()
    end)
    self.parts = { tiles = tiles, graph = graph, spikes = spikes, clock = clock, copy = copy, reset = reset }
end
