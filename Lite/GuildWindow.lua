----------------------------------------------------------------------
-- GuildOS Lite - on the game's own guild window (issue #480; UX mock /mnt/project-files/ux/addon-lite)
-- A player asked for GuildOS without a window of its own: the guild key opens the game's guild window, and Lite sits
-- under it. Two settings (`liteGuildWindow`): "min", the default, and "hidden".
--   min     a 28 px strip docked under the window (never over it): the next raid with Sign up, my attendance, and
--           the GuildOS Lite menu (copy the guild's site link, Options, hide)
--   hidden  the window exactly as the game's, nothing of ours; a chat line says how to undo it (/gos lite show)
-- And the tag of an allied guild's /g line (`liteChatTag`): its short code (default), a dot in its colour, or none
-- (GuildOS.LiteChatTag, read by AllianceLink's Link.TagText).
--
-- Taint safety (ADR-0046, as UI/BulkGuildMarks.lua): the game's guild window is only READ, by name (_G[...]) and by
-- getters (IsVisible, GetFrameStrata). Our strip is a child of UIParent anchored TO the window (the dependency runs
-- from ours to theirs). No SetScript or HookScript on a frame of the game's; the one hook is hooksecurefunc on the
-- global ToggleGuildFrame (as Core's HookGuildFrame), which only starts our own poll. The poll is an OnUpdate on OUR
-- frame, every POLL seconds, and only while the window is open; it stops when the window closes. Nothing in combat.
-- While the full GuildOS is loaded Lite yields and this file returns at its first line.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)

local CreateFrame = GuildOS.CountedCreateFrame
local L = GuildOS.L
local Compat = GuildOS.Compat

local GW = {}
GuildOS.LiteGuildWindow = GW

local POLL = 0.2
local STRIP_H = 28
local INSET = 14            -- the strip is the window's width less 2 x INSET
-- The game's guild windows by name: Blizzard_Communities (WoW: Forever, retail) and the classic panel (Anniversary).
local PANELS = { "CommunitiesFrame", "GuildFrame" }
local SITE = "https://guildos.me"

GW.MODES = { "min", "hidden" }
GW.TAGS = { "short", "dot", "off" }

----------------------------------------------------------------------
-- The two settings
----------------------------------------------------------------------
function GW:Mode()
    local m = GuildOS:GetSetting("liteGuildWindow")
    return m == "hidden" and "hidden" or "min"
end

function GW:SetMode(mode)
    mode = mode == "hidden" and "hidden" or "min"
    GuildOS:SetSetting("liteGuildWindow", mode)
    if mode == "hidden" then
        GuildOS:Print(L["GuildOS Lite is hidden from the guild window. To bring it back: /gos lite show, or Esc > Options > AddOns > GuildOS Lite."])
    else
        GuildOS:Print(L["GuildOS Lite is back on the guild window."])
    end
    self:Update()
end

function GW:TagStyle()
    local t = GuildOS:GetSetting("liteChatTag")
    return (t == "dot" or t == "off") and t or "short"
end

function GW:SetTagStyle(style)
    GuildOS:SetSetting("liteChatTag", (style == "dot" or style == "off") and style or "short")
end

function GW.TagLabel(style)
    if style == "dot" then return L["Dot"] end
    if style == "off" then return L["None"] end
    return L["Short code"]
end

-- The chat tag Link.TagText asks for (Modules/AllianceLink.lua), in place of the full addon's AllianceChat.
GuildOS.LiteChatTag = {
    IsDot = function() return GW:TagStyle() == "dot" end,
    TagFor = function(_, guild)
        local style = GW:TagStyle()
        if style == "off" then return nil end
        guild = tostring(guild or "")
        local short = GuildOS.Alliance and GuildOS.Alliance.ShortTag and GuildOS.Alliance.ShortTag(guild) or ""
        return short ~= "" and short or guild
    end,
}

----------------------------------------------------------------------
-- What the strip says (pure over the modules: tools/lite-guild-window.lua)
----------------------------------------------------------------------
local function myKey()
    return GuildOS:GetPlayerKey(Compat.PlayerName() or "?", GetRealmName())
end

-- The next raid as { title, when, going, size, mine = "yes"|nil, web = bool, id }, or nil.
function GW:NextRaid()
    local Cal = GuildOS.Calendar
    if not (Cal and Cal.GetUpcoming) then return nil end
    local ok, list = pcall(Cal.GetUpcoming, Cal, false)
    if not ok or type(list) ~= "table" then return nil end
    for _, e in ipairs(list) do
        if e.kind == "RAID" or e.kind == nil then
            local comp = Cal:GetComposition(e) or {}
            local web = Cal:IsWebEvent(e) and true or false
            local mine
            if web then
                local me = Cal.SignupKey(Compat.PlayerName())
                for _, s in ipairs(Cal:WebAnswers(e)) do
                    if me and Cal.SignupKey(s.name) == me and s.status == "yes" then mine = "yes" end
                end
            else
                local r = Cal:MyRsvp(e)
                mine = r and r.status == "yes" and "yes" or nil
            end
            return { id = e.id, title = e.title or L["Raid"], when = e.when or 0, going = comp.yes or 0,
                size = tonumber(e.size) or 0, mine = mine, web = web }
        end
    end
    return nil
end

-- My attendance as the guild counts it (RaidTracker), and the nights it counts over (the core's recorded nights,
-- less the excused ones: GetAttendancePercent's own base), or nil before any night was recorded. The strip prints
-- both, so the number says what it covers (UX).
function GW:Attendance()
    local RT = GuildOS.RaidTracker
    if not (RT and RT.GetAttendancePercent and RT.GetTotalSessions) then return nil end
    local key = myKey()
    local ok, att = pcall(RT.GetAttendance, RT, key)
    if not ok or type(att) ~= "table" or (att.raids or 0) == 0 then return nil end
    local ok1, group = pcall(RT.GetPlayerGroup, RT, key)
    group = ok1 and group or nil
    local okT, total = pcall(RT.GetTotalSessions, RT, group)
    local okE, excused = pcall(RT.ExcusedLockouts, RT, key, group, false)
    total = (okT and tonumber(total) or 0) - (okE and tonumber(excused) or 0)
    if total <= 0 then return nil end
    local ok2, pct = pcall(RT.GetAttendancePercent, RT, key, group)
    if not ok2 or not tonumber(pct) then return nil end
    return tonumber(pct), total
end

function GW.AttendanceLine(pct, nights)
    if not pct then return "" end
    return string.format(L["Your attendance: %d%% (%d raids)"], pct, nights or 0)
end

-- The guild's page on the site when its recruiting ad named its slug, else nil: a bare guildos.me looks like a
-- broken link (UX), so with no page the menu has no "copy" line.
function GW:SiteLink()
    local GF = GuildOS.GuildFinder
    local mine = GetGuildInfo and GetGuildInfo("player")
    if GF and GF.All and mine then
        local ok, ads = pcall(GF.All, GF)
        if ok and type(ads) == "table" then
            for _, ad in ipairs(ads) do
                if ad.u and ad.n == mine then return SITE .. "/g/" .. ad.u .. "?utm_source=addon" end
            end
        end
    end
    return nil
end

-- A site raid's own page (/r/<id>, the site's open signup link), for "Sign up on the site".
function GW.RaidLink(r)
    if not (r and r.web and type(r.id) == "string") then return nil end
    local id = r.id:match("^web:(.+)$")
    if not id or id == "" then return nil end
    return SITE .. "/r/" .. id:gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end)
        .. "?utm_source=addon"
end

-- The raid's line: "Hyjal Summit · Thu 21:00 · 18/25 · you: not signed up".
function GW.RaidLine(r)
    if not r then return L["No raid planned"] end
    local when = (r.when or 0) > 0 and GuildOS:LocalDate("%a %H:%M", r.when) or ""
    local count = r.size > 0 and string.format("%d/%d", r.going, r.size) or tostring(r.going)
    local parts = { r.title }
    if when ~= "" then parts[#parts + 1] = when end
    parts[#parts + 1] = "|cff33dd33" .. count .. "|r"
    parts[#parts + 1] = r.mine == "yes" and L["you: signed up"] or L["you: not signed up"]
    return table.concat(parts, " \194\183 ")
end

----------------------------------------------------------------------
-- The strip
----------------------------------------------------------------------
local strip, driver, elapsed, ticks = nil, nil, 0, 0
local REDRAW = 10   -- polls between two redraws of an open strip (2 s)

local function shownPanel()
    for _, n in ipairs(PANELS) do
        local p = _G[n]
        if type(p) == "table" and p.IsVisible and p:IsVisible() then return p end
    end
end

function GW:SignUp()
    local r = self:NextRaid()
    if not r then return end
    if r.web then
        -- Planned on the site: the answer is given there (#146), so the button already says "on the site" and hands
        -- over the raid's link (the game has no clipboard: the box selects it for Ctrl+C).
        local link = GW.RaidLink(r)
        if link then
            GuildOS:ShowExportPopup(r.title or L["Raid"], link)
            GuildOS:Print(L["Link selected: press Ctrl+C, then paste it in your browser."])
        end
        return
    end
    local Cal = GuildOS.Calendar
    if Cal and Cal.Rsvp and r.id then
        Cal:Rsvp(r.id, "yes")
        self:Update()
    end
end

function GW:ShowMenu(anchor)
    Compat.ShowMenu("GuildOSLiteGuildMenu", anchor, function(add)
        add({ text = "GuildOS Lite", title = true })
        local link = GW:SiteLink()
        if link then
            add({ text = L["Copy the guild's site link"], func = function()
                GuildOS:ShowExportPopup(L["The guild's site"], link)
            end })
        end
        add({ text = L["Options (Esc > Options > AddOns)"], func = function() GuildOS:OpenLiteOptions() end })
        add({ text = L["Hide from the guild window"], func = function() GW:SetMode("hidden") end })
    end)
end

local function build()
    local f = CreateFrame("Frame", "GuildOSLiteGuildStrip", UIParent)
    f:SetHeight(STRIP_H)
    f:Hide()
    -- The game's own pieces only: the dark dialog background, and the tooltip's divider as the gold edges.
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Background-Dark")
    for _, edge in ipairs({ "TOP", "BOTTOM" }) do
        local line = f:CreateTexture(nil, "BORDER")
        line:SetHeight(4)
        line:SetPoint(edge .. "LEFT", 0, edge == "TOP" and 2 or -2)
        line:SetPoint(edge .. "RIGHT", 0, edge == "TOP" and 2 or -2)
        line:SetTexture("Interface\\Common\\UI-TooltipDivider-Transparent")
    end

    f.label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.label:SetPoint("LEFT", 10, 0)
    f.label:SetText(L["Next raid"])
    f.raid = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.raid:SetPoint("LEFT", f.label, "RIGHT", 6, 0)
    f.raid:SetJustifyH("LEFT")
    if f.raid.SetWordWrap then f.raid:SetWordWrap(false) end

    f.signup = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.signup:SetSize(80, 20)
    f.signup:SetText(L["Sign up"])
    f.signup:SetPoint("LEFT", f.raid, "RIGHT", 8, 0)
    f.signup:SetScript("OnClick", function() GW:SignUp() end)

    f.menu = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.menu:SetSize(104, 20)
    f.menu:SetText("GuildOS Lite")
    f.menu:SetPoint("RIGHT", -8, 0)
    f.menu:SetScript("OnClick", function(self) GW:ShowMenu(self) end)
    local arrow = f.menu:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
    arrow:SetSize(14, 14)
    arrow:SetPoint("RIGHT", -3, 0)

    f.att = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.att:SetPoint("RIGHT", f.menu, "LEFT", -12, 0)
    f.att:SetJustifyH("RIGHT")
    -- The raid's text gives way to the right side, never under it.
    f.raid:SetPoint("RIGHT", f.att, "LEFT", -100, 0)
    return f
end

-- Draws the strip under `panel`, or hides it.
function GW:Draw(panel)
    if not panel or self:Mode() == "hidden" or not IsInGuild() or InCombatLockdown() then
        if strip then strip:Hide() end
        return
    end
    strip = strip or build()
    if strip.on ~= panel then
        strip:ClearAllPoints()
        strip:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", INSET, 2)
        strip:SetPoint("TOPRIGHT", panel, "BOTTOMRIGHT", -INSET, 2)
        strip.on = panel
    end
    strip:SetFrameStrata(panel.GetFrameStrata and panel:GetFrameStrata() or "MEDIUM")
    local r = self:NextRaid()
    strip.raid:SetText(GW.RaidLine(r))
    local webRaid = r ~= nil and r.web and GW.RaidLink(r) ~= nil
    strip.signup:SetText(webRaid and L["Sign up on the site"] or L["Sign up"])
    strip.signup:SetWidth((strip.signup:GetFontString() and strip.signup:GetFontString():GetStringWidth() or 60) + 24)
    strip.signup:SetShown(r ~= nil and r.mine ~= "yes" and (not r.web or webRaid))
    strip.att:SetText(GW.AttendanceLine(self:Attendance()))
    strip:Show()
end

-- Starts the poll (when the window opens) and keeps it only while the window is open.
function GW:Update()
    driver = driver or CreateFrame("Frame")
    local panel = shownPanel()
    self:Draw(panel)
    if not panel then
        driver:SetScript("OnUpdate", nil)
        return
    end
    elapsed = 0
    driver:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + (dt or 0)
        if elapsed < POLL then return end
        elapsed = 0
        local p = shownPanel()
        if not p then
            if strip then strip:Hide() end
            driver:SetScript("OnUpdate", nil)
        else
            ticks = ticks + 1
            -- A new window, or every REDRAW polls (an answer or the roster changed what the line says).
            if not strip or not strip:IsShown() or strip.on ~= p or ticks >= REDRAW then
                ticks = 0
                GW:Draw(p)
            end
        end
    end)
end

function GW:Strip() return strip end

function GW:Refresh()
    if strip and strip:IsShown() then self:Draw(strip.on) end
end

-- The guild key, the micro button and /guild all go through ToggleGuildFrame: after it runs, look.
if type(ToggleGuildFrame) == "function" and hooksecurefunc then
    hooksecurefunc("ToggleGuildFrame", function() GW:Update() end)
end
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, ev)
    if ev == "PLAYER_REGEN_DISABLED" then
        if strip then strip:Hide() end
    else
        GW:Update()
    end
end)
