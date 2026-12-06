----------------------------------------------------------------------
-- Guild OS - Bulk actions: marks on the game's own guild panel (opt-in; ADR-0046)
-- Where the line is typed (the copy box) the officer can also click the
-- game's own Promote, Demote and Remove in its guild panel. With "Mark the queue in the game's
-- guild panel" on (Leadership > Bulk actions), while that panel is shown,
-- a small GuildOS label sits beside each of its rows whose member is in the
-- queue: the action, "sent", "done", and the next one in gold.
--
-- Taint safety (ADR-0046). The game's guild panel holds the protected
-- Promote/Demote/Remove buttons, so this file only READS it:
--   * it looks the frames up by name (_G[...]) and calls only getters on
--     them (IsShown, IsVisible, GetRight, GetText) and reads the row's
--     guildIndex field; it never calls a Blizzard UI function, never
--     SetScript/HookScript on a Blizzard frame, never writes a Blizzard
--     global or a field of a Blizzard frame, and never parents a frame to it;
--   * its own labels are children of its own holder on UIParent, mouse-off
--     (clicks fall through), anchored TO the game's rows. An addon frame
--     anchored to a Blizzard frame changes nothing of the Blizzard frame (the
--     dependency runs from ours to theirs, never the other way);
--   * it redraws from an OnUpdate on its OWN frame, polled every 0.2 s and
--     only while the option is on and a queue runs (no hook on the panel's
--     update function at all), and does nothing in combat;
--   * the roster names by index are read on GUILD_ROSTER_UPDATE, never from
--     the OnUpdate (Rule: no roster loop in an OnUpdate).
-- On a client without those frames (retail's and WoW: Forever's
-- Blizzard_Communities, a renamed panel) nothing is found and nothing is
-- drawn, and the Bulk panel does not offer the option (Supported).
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local UI = GuildOS.UI
local L = GuildOS.L
local BA = GuildOS.BulkActions

local POLL = 0.2           -- seconds between two looks at the game's panel
local MAX_ROWS = 30        -- rows looked for under each name, past any panel's count
-- The game's roster rows, by the names its guild panels give them: the classic panel's two views, and the
-- Blizzard_GuildUI roster's.
local ROW_NAMES = { "GuildFrameButton", "GuildFrameGuildStatusButton", "GuildRosterContainerButton" }
local PANELS = { "GuildFrame", "GuildRosterFrame" }

local holder, driver
local labels = {}
local indexName = {}       -- roster index -> whole name, read on GUILD_ROSTER_UPDATE
local elapsed = 0

local function readRoster()
    indexName = {}
    for i = 1, GetNumGuildMembers() or 0 do
        local name = GetGuildRosterInfo(i)
        if name then indexName[i] = name end
    end
end

local function label(i)
    local f = labels[i]
    if f then return f end
    f = CreateFrame("Frame", nil, holder)
    f:SetSize(110, 16)
    f:EnableMouse(false)
    f.icon = f:CreateTexture(nil, "OVERLAY")
    f.icon:SetSize(14, 14)
    f.icon:SetPoint("LEFT", 0, 0)
    f.icon:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
    f.text = UI:CreateText(f, "", UI.SP.META)
    f.text:SetPoint("LEFT", 16, 0)
    f.text:SetJustifyH("LEFT")
    labels[i] = f
    return f
end

local function hideAll(from)
    for i = from or 1, #labels do labels[i]:Hide() end
end

-- The game's guild panel on screen, or nil.
local function shownPanel()
    for _, n in ipairs(PANELS) do
        local p = _G[n]
        if type(p) == "table" and p.IsVisible and p:IsVisible() then return p end
    end
    return nil
end

-- Whether this client has rows the marks know (their first one exists): WoW: Forever's guild window is
-- Blizzard_Communities, whose rows are none of these, so there the opt-in is not offered at all. A load-on-demand
-- panel (Blizzard_GuildUI) counts once loaded. A lookup by name only, as everything here.
local function supported()
    for _, base in ipairs(ROW_NAMES) do
        if type(_G[base .. "1"]) == "table" then return true end
    end
    return false
end

local function textOf(kind, action)
    local C = GuildOS.Colors
    if kind == "next" then return ">> " .. BA:ActionText(action), C.gold end
    if kind == "done" then return L["done"], C.green end
    if kind == "sent" then return L["sent"], C.warn end
    return BA:ActionText(action), C.textSoft
end

-- One look: a label beside each visible row whose member is in the queue. Reads only (see the header).
local function draw()
    local panel = (not GuildOS.Compat.InCombat()) and shownPanel()
    local marks, action = BA:Marks()
    if not panel or not action then hideAll() return end
    local byShort = BA.ByShort(marks)
    local pr = panel.GetRight and panel:GetRight()
    local n = 0
    for _, base in ipairs(ROW_NAMES) do
        for i = 1, MAX_ROWS do
            local row = _G[base .. i]
            if type(row) ~= "table" then break end
            if row.IsVisible and row:IsVisible() then
                local nameFS = _G[base .. i .. "Name"]
                local text = type(nameFS) == "table" and nameFS.GetText and nameFS:GetText() or nil
                local kind = BA.RowMark(marks, byShort, indexName, tonumber(row.guildIndex), text)
                if kind then
                    n = n + 1
                    local f = label(n)
                    local t, col = textOf(kind, action)
                    f.text:SetText(t)
                    f.text:SetTextColor(col.r, col.g, col.b)
                    f.icon:SetShown(kind == "done")
                    f.text:SetPoint("LEFT", kind == "done" and 16 or 0, 0)
                    -- Just past the panel's right edge, level with the row.
                    local rr = row.GetRight and row:GetRight()
                    local dx = (pr and rr) and math.max(4, pr - rr + 4) or 4
                    f:ClearAllPoints()
                    f:SetPoint("LEFT", row, "RIGHT", dx, 0)
                    f:Show()
                end
            end
        end
    end
    hideAll(n + 1)
end

local function onUpdate(_, dt)
    elapsed = elapsed + (dt or 0)
    if elapsed < POLL then return end
    elapsed = 0
    GuildOS:SafeCall(draw)
end

-- On only while the option is on and a queue runs: else no OnUpdate at all.
local function sync()
    local on = BA:GuildMarksOn() and BA:Queue() ~= nil
    if on then
        if not holder then
            holder = CreateFrame("Frame", nil, UIParent)
            holder:SetFrameStrata("HIGH")
            holder:SetAllPoints(UIParent)
            holder:EnableMouse(false)
            driver = CreateFrame("Frame", nil, holder)
            GuildOS.Compat.RegisterEvent(driver, "GUILD_ROSTER_UPDATE")
            driver:SetScript("OnEvent", function() GuildOS:SafeCall(readRoster) end)
            readRoster()
        end
        holder:Show()
        driver:SetScript("OnUpdate", onUpdate)
        elapsed = POLL
    elseif holder then
        driver:SetScript("OnUpdate", nil)
        hideAll()
        holder:Hide()
    end
end

if BA then BA.marksUI = sync end

-- What tools/bulk-actions.lua reaches.
GuildOS.BulkGuildMarks = { Sync = function() sync() end, Draw = function() draw() end, Supported = supported,
    Labels = function() return labels end, ReadRoster = function() readRoster() end }
