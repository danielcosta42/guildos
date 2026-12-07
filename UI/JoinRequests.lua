----------------------------------------------------------------------
-- Guild OS - Join requests, the guild's side (specs/071-o-recrutamento in guildos-web, the mock's tab 3)
-- A discreet notice when somebody asks the guild to take them, and the "Join requests" list an officer
-- opens from it: Invite, Whisper, Decline. Every rule lives in Modules/JoinRequests.lua; this file draws
-- the rows and calls it (Rule 10). Nothing here opens by itself: the notice is a button, not the list.
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local UI = GuildOS.UI
local C  = GuildOS.Colors
local L  = GuildOS.L

local function JR() return GuildOS.JoinRequests end

local WIDTH, HEIGHT = 640, 400
local ROW_H, MAX_ROWS = 64, 50
local TOAST_SECONDS = 10

local ROLE_NAME = { TANK = L["Tank"], HEALER = L["Healer"], DPS = L["DPS"] }

local function className(class)
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or class
end

-- "3 open", and "1 open" where the language has a singular.
function GuildOS:JoinRequestsOpenText(n)
    if n == 1 then return L["1 open"] end
    return string.format(L["%d open"], n)
end

-- "Paladin 12 · Healer" (the mock's list) or "Paladin 12, Healer" (its notice), whatever of it the request carried.
local function Detail(r, sep)
    local parts = {}
    if r.class or r.level then
        parts[#parts + 1] = ((r.class and className(r.class) or "") .. " " .. (r.level or "")):gsub("^%s+", ""):gsub("%s+$", "")
    end
    if r.role then parts[#parts + 1] = ROLE_NAME[r.role] end
    return table.concat(parts, sep or " \194\183 ")
end

-- "1h ago · came from the site", "yesterday · Invited by Bruno Reis"...
local function Meta(r)
    local parts = { GuildOS:TimeAgo(r.at) }
    if r.status == "invited" then
        parts[#parts + 1] = string.format(L["Invited by %s"], r.decidedBy or "?")
    elseif r.status == "declined" then
        parts[#parts + 1] = string.format(L["Declined by %s"], r.decidedBy or "?")
    elseif r.status == "expired" then
        parts[#parts + 1] = L["expired"]
    else
        parts[#parts + 1] = L["came from the site"]
    end
    return table.concat(parts, " \194\183 ")
end

local function Build()
    local f = CreateFrame("Frame", "GuildOSJoinRequests", UIParent, "BackdropTemplate")
    f:SetSize(WIDTH, HEIGHT)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true); f:EnableMouse(true)
    table.insert(UISpecialFrames, "GuildOSJoinRequests")

    -- A floating window (the mockup's .fw): "Join requests" in its header, how many are open beside it.
    local Kit = rawget(GuildOS, "Kit")
    local count, top
    if Kit then
        Kit:Dress(f, L["Join requests"])
        count = f.subText
        top = Kit.HEADER_H + 6
    else
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = GuildOS.UI:Edge(f) })
        f:SetBackdropColor(0.058, 0.058, 0.075, 0.98)
        f:SetBackdropBorderColor(C.border.r, C.border.g, C.border.b, C.border.a)
        UI:StylePopup(f)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", function(self) self:StartMoving() end)
        f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
        local title = UI:CreateTitle(f, L["Join requests"], 14)
        title:SetPoint("TOPLEFT", 14, -12)
        count = UI:CreateText(f, "", 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
        count:SetPoint("TOPRIGHT", -40, -15)
        local close = UI:CreateCloseButton(f)
        close:SetPoint("TOPRIGHT", -6, -6)
        close:SetScript("OnClick", function() f:Hide() end)
        top = 40
    end

    local scroll, content = UI:CreateScrollFrame(f, "GuildOSJoinRequestsScroll")
    scroll:SetPoint("TOPLEFT", 8, -top)
    scroll:SetPoint("BOTTOMRIGHT", -28, 10)
    content:SetSize(WIDTH - 40, 1)

    local empty = UI:CreateText(f, L["Nobody has asked to join yet."], 11, C.label.r, C.label.g, C.label.b)
    empty:SetPoint("TOP", 0, -120)

    -- A note is one line until its row is clicked (#421); the ids of the rows unfolded, for this session.
    local expanded = {}
    local rows = {}
    local function Row(i)
        if rows[i] then return rows[i] end
        local row = CreateFrame("Button", nil, content)
        row:SetSize(WIDTH - 40, ROW_H)
        -- The rows apart by the window's dark line (the mockup's `.fw .li`).
        local sep = row:CreateTexture(nil, "BACKGROUND")
        sep:SetTexture("Interface\\Buttons\\WHITE8x8")
        sep:SetPoint("BOTTOMLEFT", 0, 0)
        sep:SetPoint("BOTTOMRIGHT", 0, 0)
        if UI.Hairline then UI:Hairline(sep) end
        sep:SetVertexColor(C.line.r, C.line.g, C.line.b, 1)
        row:EnableMouse(true); row:RegisterForClicks("LeftButtonUp")
        row.name = UI:CreateText(row, "", 12)
        row.name:SetPoint("TOPLEFT", 6, -8)
        row.detail = UI:CreateText(row, "", 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
        row.detail:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
        row.note = UI:CreateText(row, "", 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
        row.note:SetPoint("TOPLEFT", 6, -26)
        row.note:SetWidth(330); row.note:SetJustifyH("LEFT"); row.note:SetWordWrap(false)
        row.meta = UI:CreateText(row, "", UI.SP.META, C.label.r, C.label.g, C.label.b)
        row.meta:SetWidth(330); row.meta:SetJustifyH("LEFT"); row.meta:SetWordWrap(false)
        row.decline = UI:CreateButton(row, L["Decline"], 70, 24)
        -- Where it always was in a one-line row, and still there when the note opens below.
        row.decline:SetPoint("TOPRIGHT", -6, -(ROW_H - 24) / 2)
        UI:SetButtonVariant(row.decline, "danger")
        row.whisper = UI:CreateButton(row, L["Whisper"], 76, 24)
        row.whisper:SetPoint("RIGHT", row.decline, "LEFT", -6, 0)
        row.invite = UI:CreateButton(row, L["Invite"], 76, 24)
        row.invite:SetPoint("RIGHT", row.whisper, "LEFT", -6, 0)
        UI:SetButtonVariant(row.invite, "primary")
        -- The guild family (Family:Forward): a family officer sends the person to another guild of it. Left of
        -- Invite where Invite shows, else left of Whisper (Refresh places it); the note gives it room.
        row.send = UI:CreateButton(row, L["Send"], 70, 24)
        row.send:Hide()
        rows[i] = row
        return row
    end

    function f.Refresh()
        local list = JR():List()
        local open = JR():OpenCount()
        count:SetText(GuildOS:JoinRequestsOpenText(open))
        empty:SetShown(#list == 0)
        local y = 0
        for i, r in ipairs(list) do
            if i > MAX_ROWS then break end
            local row = Row(i)
            row.name:SetText(r.character)
            if r.class and GuildOS.ClassColors and GuildOS.ClassColors[r.class] then
                local cr, cg, cb = GuildOS:GetClassColor(r.class)
                row.name:SetTextColor(cr, cg, cb)
            else
                row.name:SetTextColor(C.text.r, C.text.g, C.text.b)
            end
            local detail, note, meta = Detail(r), r.note and ("\226\128\156" .. r.note .. "\226\128\157") or "", Meta(r)
            row.detail:SetText(detail)
            -- The note was cleaned when it arrived (GuildFinder.Text: no codes, one line, 120 characters);
            -- here it only wraps, in the row once clicked and always in the tooltip.
            local unfolded = r.note and expanded[r.id] or false
            row.note:SetWordWrap(unfolded)
            row.note:SetText(note)
            row.meta:SetText(meta)
            row.meta:ClearAllPoints()
            local h = ROW_H
            if unfolded then
                row.meta:SetPoint("TOPLEFT", row.note, "BOTTOMLEFT", 0, -6)
                h = math.max(ROW_H, math.ceil(26 + (row.note:GetStringHeight() or 0) + 6 + 18))
            else
                row.meta:SetPoint("TOPLEFT", 6, -44)
            end
            row:SetHeight(h)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -y)
            y = y + h
            local lines = {}
            if detail ~= "" then lines[#lines + 1] = { text = detail, r = C.textSoft.r, g = C.textSoft.g, b = C.textSoft.b, wrap = true } end
            if note ~= "" then lines[#lines + 1] = note end
            lines[#lines + 1] = { text = meta, r = C.label.r, g = C.label.g, b = C.label.b, wrap = true }
            UI:AddTooltip(row, r.character, lines)
            row:SetScript("OnClick", function()
                if not r.note then return end
                expanded[r.id] = not expanded[r.id] or nil
                f.Refresh()
            end)
            local isOpen = r.status == "open"
            -- Invite is whoever the game lets invite; deciding is an officer's, and Decline would do nothing for anybody else.
            -- Anniversary and retail let an addon invite from a click (#449); WoW: Forever lets none (#256).
            row.invite:SetShown(isOpen and GuildOS.Compat.AddonMayInvite()); row.whisper:SetShown(true); row.decline:SetShown(isOpen and JR():CanDecide())
            row.invite:SetEnabled(isOpen and JR():CanInvite(r.id))
            -- Both are the player's own click: the invite is the game's, started by this very button.
            row.invite:SetScript("OnClick", function() JR():Invite(r.id) end)
            -- Send to another guild of the family: only an open request, only for a family officer.
            local Fam = GuildOS.Family
            local canSend = isOpen and Fam ~= nil and Fam:Active() and Fam:CanForward() and #Fam:OtherGuilds() > 0
            row.send:SetShown(canSend)
            row.send:ClearAllPoints()
            row.send:SetPoint("RIGHT", row.invite:IsShown() and row.invite or row.whisper, "LEFT", -6, 0)
            row.send:SetScript("OnClick", function(self) GuildOS:ShowFamilySendMenu(self, r.character) end)
            row.note:SetWidth(canSend and 250 or 330); row.meta:SetWidth(canSend and 250 or 330)
            row.decline:SetScript("OnClick", function() JR():Decide(r.id, "declined") end)
            row.whisper:SetScript("OnClick", function() ChatFrame_OpenChat("/w " .. GuildOS:WhisperTarget(r.character) .. " ") end)
            row:Show()
        end
        for i = #list + 1, #rows do rows[i]:Hide() end
        content:SetHeight(math.max(1, y))
    end

    JR():Listen(function()
        if f:IsShown() then f.Refresh() end
    end)
    return f
end

-- The family's other guilds under the Send button (Family:Forward), and the switch that whispers the player where they
-- go (this character's, Family:ForwardWhispers): a menu even for one guild, so the switch is where the send is. Made on
-- the first click, like the roster's menu (issue #493).
local sendMenu
function GuildOS:ShowFamilySendMenu(anchor, character)
    local Fam = GuildOS.Family
    local guilds = Fam and Fam:OtherGuilds() or {}
    if #guilds == 0 then return end
    if not UIDropDownMenu_Initialize then
        if #guilds == 1 then Fam:Forward(character, guilds[1]) end
        return
    end
    sendMenu = sendMenu or CreateFrame("Frame", "GuildOSFamilySendMenu", UIParent, "UIDropDownMenuTemplate")
    UIDropDownMenu_Initialize(sendMenu, function(_, level)
        local info = UIDropDownMenu_CreateInfo()
        info.text, info.isTitle, info.notCheckable = L["Send to family guild"], true, true
        UIDropDownMenu_AddButton(info, level)
        for _, g in ipairs(guilds) do
            info = UIDropDownMenu_CreateInfo()
            info.text, info.notCheckable = g, true
            info.func = function() Fam:Forward(character, g) end
            UIDropDownMenu_AddButton(info, level)
        end
        info = UIDropDownMenu_CreateInfo()
        info.text, info.isNotRadio, info.keepShownOnClick = L["Whisper the player where they go"], true, true
        info.checked = Fam:ForwardWhispers()
        info.func = function() Fam:SetForwardWhispers(not Fam:ForwardWhispers()) end
        UIDropDownMenu_AddButton(info, level)
    end, "MENU")
    ToggleDropDownMenu(1, nil, sendMenu, anchor or "cursor", 0, 0)
end

function GuildOS:ShowJoinRequests()
    if not JR() then return end
    local f = self.joinRequestsFrame or Build()
    self.joinRequestsFrame = f
    -- The site's requests come with the last export the companion left; read them now.
    GuildOS:SafeCall(JR().Refresh, JR())
    if self.SetMinimapAlert then self:SetMinimapAlert(false) end
    f.Refresh()
    f:Show(); f:Raise()
end

----------------------------------------------------------------------
-- The notice (the mock's "Novo pedido de guilda"): one small box, ten seconds, a click to see the list.
-- The minimap button lights too, which is what is on screen while the officer plays.
----------------------------------------------------------------------
local toast
local function BuildToast()
    local t = CreateFrame("Button", "GuildOSJoinRequestToast", UIParent, "BackdropTemplate")
    t:SetSize(280, 62)
    t:SetPoint("TOP", 0, -150)
    t:SetFrameStrata("DIALOG")
    -- The mockup's notice: the window's metal frame and dark body, a green "+" glyph, the title in Cinzel gold.
    local x = 10
    if GuildOS.Style and GuildOS.Style.Paint then
        t:SetSize(300, 62)
        GuildOS.Style:Paint(t, "window")
        t:SetBackdropColor(0.114, 0.075, 0.039, 0.98)
        local glyph = UI:CreateGlyph(t, 30)
        glyph:SetPoint("LEFT", 12, 0)
        glyph:Set("+", C.ok)
        x = 52
    else
        t:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = GuildOS.UI:Edge(t) })
        t:SetBackdropColor(0.058, 0.058, 0.075, 0.98)
        t:SetBackdropBorderColor(C.gold.r, C.gold.g, C.gold.b, 0.9)
    end
    t.title = UI:CreateTitle(t, L["New guild request"], 12)
    t.title:SetPoint("TOPLEFT", x, -9)
    t.who = UI:CreateText(t, "", 11)
    t.who:SetPoint("TOPLEFT", x, -27)
    t.who:SetWidth(290 - x); t.who:SetJustifyH("LEFT"); t.who:SetWordWrap(false)
    t.hint = UI:CreateText(t, L["Click to see"], UI.SP.META, C.label.r, C.label.g, C.label.b)
    t.hint:SetPoint("TOPLEFT", x, -44)
    t:SetScript("OnClick", function(self)
        self:Hide()
        GuildOS:ShowJoinRequests()
    end)
    t:Hide()
    return t
end

-- Somebody asked this guild (an officer's client only; Modules/JoinRequests.lua says when).
function GuildOS:JoinRequestsHeard(r)
    if self.SetMinimapAlert then self:SetMinimapAlert(true) end
    if not (UI and r) then return end
    -- Never in combat, one popup at a time (audit B21): the minimap lights now, the notice waits.
    self:ShowWhenClear("joinrequest:" .. tostring(r.character), function() return self:_JoinRequestToastNow(r) end)
end

function GuildOS:_JoinRequestToastNow(r)
    toast = toast or BuildToast()
    local detail = Detail(r, ", ")
    toast.who:SetText(r.character .. (detail ~= "" and (", " .. detail) or ""))
    -- The line above is cut to the box; the whole of it, and the note, wrap in the tooltip (#421).
    local lines = {}
    if detail ~= "" then lines[#lines + 1] = { text = detail, r = C.textSoft.r, g = C.textSoft.g, b = C.textSoft.b, wrap = true } end
    if r.note then lines[#lines + 1] = "\226\128\156" .. r.note .. "\226\128\157" end
    UI:AddTooltip(toast, r.character, lines)
    toast.shownAt = GetTime()
    toast:Show()
    local shownAt = toast.shownAt
    GuildOS.Compat.After(TOAST_SECONDS, function()
        if toast and toast.shownAt == shownAt then toast:Hide() end
    end)
    return toast
end
