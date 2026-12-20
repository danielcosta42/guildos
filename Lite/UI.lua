----------------------------------------------------------------------
-- GuildOS Lite - the plain Blizzard pieces (issue #480)
-- Lite has no GuildOS skin and no window of its own. The few frames the shared modules still draw (the loot
-- master's table and the raider's roll popup, in Modules/LootMaster.lua) ask GuildOS.UI for their parts; here
-- every part is the game's own: UIPanelButtonTemplate, InputBoxTemplate, UIPanelScrollFrameTemplate,
-- UIPanelCloseButton, a frame template (Compat.StockWindow) and the GameFont objects. No texture of ours, no
-- backdrop, no font file: tools/lite-boot.lua checks it.
--
-- GuildOS:ShowDialog is here too, for the shared modules' confirmations: a frame of its own made of the same
-- pieces, never the game's StaticPopup pool, which an addon taints (UI/Helpers.lua, #315: WoW: Forever's gamepad
-- UI then blocks its protected calls).
--
-- The full addon's window is absent: UI:OpenWindow and UI:ToggleMain open Lite's page of the game's Options
-- (Lite/Options.lua), or say the screen is the full GuildOS's.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)

local CreateFrame = GuildOS.CountedCreateFrame
local L = GuildOS.L
local Compat = GuildOS.Compat

local UI = {}
GuildOS.UI = UI
UI.LITE = true
UI.GAP = 8
UI.SP = { GAP = 8, FIELD = 22, META = 10, BODY = 12, TITLE = 14 }
UI.SCROLL_GUTTER = 26   -- UIPanelScrollFrameTemplate's bar, outside the frame's right edge
UI.STATUS_INK = {}

----------------------------------------------------------------------
-- Text: the game's font objects
----------------------------------------------------------------------
local function textFont(size)
    return (tonumber(size) or 12) <= 10 and "GameFontHighlightSmall" or "GameFontHighlight"
end
local function headFont(size)
    size = tonumber(size) or 12
    if size >= 14 then return "GameFontNormalLarge" end
    return size <= 10 and "GameFontNormalSmall" or "GameFontNormal"
end

function UI:CreateText(parent, text, size, r, g, b)
    local fs = parent:CreateFontString(nil, "OVERLAY", textFont(size))
    fs:SetText(text or "")
    if r and g and b then fs:SetTextColor(r, g, b) end
    return fs
end

function UI:CreateHeaderText(parent, text, size)
    local fs = parent:CreateFontString(nil, "OVERLAY", headFont(size))
    fs:SetText(text or "")
    return fs
end
UI.CreateSectionTitle = UI.CreateHeaderText

function UI:CreateTitle(parent, text, size)
    return self:CreateHeaderText(parent, text, size or 14)
end

-- A rule: a 1px line of flat colour, no texture file.
function UI:CreateSeparator(parent)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetHeight(1)
    if t.SetColorTexture then t:SetColorTexture(1, 1, 1, 0.15) end
    return t
end

-- A chip of text (where the raider stands in the rule): the game's small font, no frame art.
function UI:CreateBadge(parent, text)
    local b = CreateFrame("Frame", nil, parent)
    b:SetHeight(16)
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", 0, 0)
    b.text = fs
    function b:SetText(s)
        fs:SetText("\194\183 " .. (s or ""))
        self:SetWidth(math.max(10, (fs:GetStringWidth() or 40) + 8))
    end
    function b:GetText() return fs:GetText() end
    b:SetText(text)
    return b
end

----------------------------------------------------------------------
-- Buttons, inputs, the dropdown
----------------------------------------------------------------------
-- btn.label stands for the button's own text, as the shared code reads it (UI/Helpers.lua's buttons have one).
local function labelOf(btn)
    return {
        SetText = function(_, s) btn:SetText(s or "") end,
        GetText = function() return btn:GetText() end,
        SetTextColor = function() end,
        SetPoint = function() end, ClearAllPoints = function() end, SetJustifyH = function() end,
        SetWordWrap = function() end, GetStringWidth = function() return btn:GetTextWidth() or 0 end,
        -- The text's width, as LootMaster:LayoutMine narrows a label to its button (the template's own font string).
        SetWidth = function(_, w)
            local fs = btn.GetFontString and btn:GetFontString()
            if fs and fs.SetWidth then fs:SetWidth(w) end
        end,
    }
end

function UI:CreateButton(parent, text, width, height, name)
    local b = CreateFrame("Button", name, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 100, height or 22)
    b:SetText(text or "")
    b.label = labelOf(b)
    return b
end

function UI:SetButtonVariant(btn) return btn end
function UI:SetSelected(btn, on)
    if on then btn:LockHighlight() else btn:UnlockHighlight() end
end

function UI:CreateInput(parent, width, height, opts)
    opts = opts or {}
    local box
    if opts.multiline then
        box = CreateFrame("EditBox", nil, parent)
        box:SetFontObject("ChatFontNormal")
        box:SetMultiLine(true)
    else
        box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    end
    box:SetSize(width or 160, height or 22)
    box:SetAutoFocus(false)
    if opts.numeric then box:SetNumeric(true) end
    if opts.max then box:SetMaxLetters(opts.max) end
    box:HookScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return box
end

-- A choice among a few values: a game button that names the value and steps to the next on a click (the
-- previous on a right-click). opts as UI/Helpers.lua's dropdown: SetOptions({ { value, text } }), SetValue,
-- GetValue, Select, SetPlaceholder; onSelect(self, value) is called on a click.
function UI:CreateDropdown(parent, width, height)
    local dd = self:CreateButton(parent, "", width or 140, height or 22)
    dd:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    dd.options, dd.placeholder = {}, ""
    local function textOf(value)
        for _, o in ipairs(dd.options) do if o.value == value then return o.text or tostring(value) end end
    end
    function dd:SetOptions(list) self.options = list or {}; self:SetValue(self.value) end
    function dd:SetPlaceholder(s) self.placeholder = s or ""; if not textOf(self.value) then self:SetText(self.placeholder) end end
    function dd:SetValue(v) self.value = v; self:SetText(textOf(v) or self.placeholder) end
    function dd:GetValue() return self.value end
    function dd:Select(v) self:SetValue(v); if self.onSelect then self:onSelect(v) end end
    function dd:Open() end
    function dd:Close() end
    dd:SetScript("OnClick", function(self, button)
        local n = #self.options
        if n == 0 then return end
        local at = 0
        for i, o in ipairs(self.options) do if o.value == self.value then at = i end end
        at = (button == "RightButton") and ((at - 2) % n + 1) or (at % n + 1)
        self:Select(self.options[at].value)
    end)
    return dd
end

function UI:CreateCloseButton(parent)
    if parent.closeBtn then return parent.closeBtn end
    local b = CreateFrame("Button", nil, parent, "UIPanelCloseButton")
    b:SetPoint("TOPRIGHT", -2, -2)
    parent.closeBtn = b
    return b
end

----------------------------------------------------------------------
-- Frames, scrolling, tables
----------------------------------------------------------------------
-- A window: the game's frame template (Compat.StockWindow). Its title bar holds the shared code's title; the
-- close button is the template's.
function UI:CreatePanel(parent, name)
    local f = Compat.StockWindow(name, "")
    if parent and parent ~= UIParent then f:SetParent(parent) end
    f:ClearAllPoints()   -- the caller places it
    return f
end

function UI:CreateScrollFrame(parent, name)
    local scroll = CreateFrame("ScrollFrame", name, parent, "UIPanelScrollFrameTemplate")
    local child = CreateFrame("Frame", name and (name .. "Child") or nil, scroll)
    scroll:SetScrollChild(child)
    child:SetWidth(scroll:GetWidth())
    child:SetHeight(1)
    return scroll, child
end

function UI:CreateTableHeader(parent, height)
    local head = CreateFrame("Frame", nil, parent)
    head:SetHeight(height or 18)
    return head
end

-- The full addon's look has nothing to do here.
function UI:Edge() return 1 end
function UI:Hairline() end
function UI:StylePopup() end
function UI:SkinScrollBar() end
function UI:RefreshHairlines() end
function UI:GetFeature() return nil end
function UI:OnFeatureToggled() end
function UI:RegisterTourAnchor() end

-- Pure layout, as UI/Layout.lua's.
function UI:FlowRows(widths, available, gap)
    gap = gap or 0
    local rows, current, used = {}, {}, 0
    for i, w in ipairs(widths) do
        local advance = (#current > 0) and (gap + w) or w
        if #current > 0 and used + advance > available then
            rows[#rows + 1] = current
            current, used = {}, 0
            advance = w
        end
        current[#current + 1] = i
        used = used + advance
    end
    if #current > 0 then rows[#rows + 1] = current end
    return rows
end

-- Columns by their minimum, weight and priority (UI/Layout.lua's ResolveColumns): the lowest-priority droppable
-- columns go until the rest fit, and what is left over is shared by weight.
function UI:ResolveColumns(spec, width, gap)
    gap = gap or 0
    width = math.max(width or 0, 0)
    local shown = {}
    for i = 1, #spec do shown[i] = true end
    local function needed()
        local total, n = 0, 0
        for i, c in ipairs(spec) do
            if shown[i] then total, n = total + c.min, n + 1 end
        end
        if n > 1 then total = total + gap * (n - 1) end
        return total
    end
    while needed() > width do
        local victim, worst
        for i, c in ipairs(spec) do
            if shown[i] and not c.required and (not worst or c.priority < worst) then victim, worst = i, c.priority end
        end
        if not victim then break end
        shown[victim] = false
    end
    local slack = math.max(0, width - needed())
    local weightSum = 0
    for i, c in ipairs(spec) do if shown[i] then weightSum = weightSum + (c.weight or 0) end end
    local out, byKey, x = {}, {}, 0
    for i, c in ipairs(spec) do
        local col = { key = c.key, min = c.min, shown = shown[i], x = x, w = 0 }
        if shown[i] then
            local extra = weightSum > 0 and math.floor(slack * (c.weight or 0) / weightSum) or 0
            col.w = c.min + extra
            x = x + col.w + gap
        end
        out[#out + 1] = col
        byKey[c.key] = col
    end
    out.byKey = byKey
    return out
end

function UI:BindScrollChildWidth(scroll, child, inset)
    inset = inset or 0
    local function apply()
        local w = scroll:GetWidth()
        if type(w) == "number" and w > 1 then child:SetWidth(math.max(1, w - inset)) end
    end
    scroll:SetScript("OnSizeChanged", apply)
    scroll:HookScript("OnShow", apply)
    apply()
    return apply
end

function UI:MakeResponsive(container, layoutFn)
    local function apply()
        container.__layoutPending = false
        local w, h = container:GetWidth(), container:GetHeight()
        if not w or not h or w < 1 or h < 1 then return end
        GuildOS:SafeCall(function() layoutFn(container, w, h) end)
    end
    container:SetScript("OnSizeChanged", function(self)
        if self.__layoutPending then return end
        self.__layoutPending = true
        C_Timer.After(0, apply)
    end)
    container:HookScript("OnShow", function() C_Timer.After(0, apply) end)
    if container:IsVisible() then C_Timer.After(0, apply) end
end

----------------------------------------------------------------------
-- The full addon's window: Lite's page of the game's Options instead
----------------------------------------------------------------------
local OPTIONS_TABS = { settings = true, web = true, home = true }

function UI:OpenWindow(tab)
    if tab == nil or OPTIONS_TABS[tab] then
        GuildOS:OpenLiteOptions()
    else
        GuildOS:Print(L["That screen is in the full GuildOS. GuildOS Lite keeps the data and guildos.me working; type /gos for its settings."])
    end
end

function UI:ToggleMain() GuildOS:OpenLiteOptions() end

----------------------------------------------------------------------
-- GuildOS:ShowDialog (UI/Helpers.lua's contract): GuildOS.Dialogs[which] in StaticPopup's field names, shown in a
-- frame of the game's pieces of its own.
----------------------------------------------------------------------
local DIALOG_W = 360
local dialogs = {}

local function accept(f)
    local def = f.def
    if not def then return end
    f.answered = true
    if def.OnAccept then GuildOS:SafeCall(def.OnAccept, f, f.data, f.data2) end
    f:Hide()
end

local function newDialog(i)
    local name = "GuildOSLiteDialog" .. i
    local f = Compat.StockWindow(name, "GuildOS Lite", DIALOG_W, 140)
    f:ClearAllPoints()
    f:SetPoint("TOP", UIParent, "TOP", 0, -120 - (i - 1) * 150)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.text:SetPoint("TOP", 0, f.contentTop - 8)
    f.text:SetWidth(DIALOG_W - 40)
    local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    box:SetSize(240, 22)
    box:SetPoint("BOTTOM", 0, 46)
    box:SetAutoFocus(false)
    box:SetScript("OnEnterPressed", function(self)
        local def = f.def
        if def and def.EditBoxOnEnterPressed then GuildOS:SafeCall(def.EditBoxOnEnterPressed, self, f.data) else accept(f) end
    end)
    box:SetScript("OnEscapePressed", function(self)
        local def = f.def
        if def and def.EditBoxOnEscapePressed then GuildOS:SafeCall(def.EditBoxOnEscapePressed, self, f.data) else f:Hide() end
    end)
    f.editBox = box
    f.button1 = UI:CreateButton(f, "", 130, 22)
    f.button1:SetScript("OnClick", function() accept(f) end)
    f.button2 = UI:CreateButton(f, "", 130, 22)
    f.button2:SetScript("OnClick", function() f:Hide() end)
    f.button3 = UI:CreateButton(f, "", 266, 22)
    f.button3:SetPoint("BOTTOM", 0, 12)
    f.button3:SetScript("OnClick", function()
        local def = f.def
        if not def then return end
        f.answered = true
        if def.OnAlt then GuildOS:SafeCall(def.OnAlt, f, f.data, f.data2) end
        f:Hide()
    end)
    f:SetScript("OnHide", function(self)
        if self:IsShown() then return end
        local def, data = self.def, self.data
        self.def, self.data, self.data2 = nil, nil, nil
        if not def then return end
        if not self.answered and def.OnCancel then GuildOS:SafeCall(def.OnCancel, self, data, "clicked") end
        if def.OnHide then GuildOS:SafeCall(def.OnHide, self, data) end
    end)
    table.insert(UISpecialFrames, name)
    dialogs[i] = f
    return f
end

function GuildOS:ShowDialog(which, textArg1, textArg2, data)
    local def = self.Dialogs[which]
    if not def then return nil end
    local f
    for _, d in ipairs(dialogs) do
        if d:IsShown() and d.which == which then f = d; break end
    end
    if f then
        f.def = nil
        f:Hide()
    else
        for _, d in ipairs(dialogs) do
            if not d:IsShown() then f = d; break end
        end
    end
    f = f or newDialog(#dialogs + 1)
    f.which, f.def, f.data, f.data2, f.answered = which, def, data, nil, false
    f.showing = (f.showing or 0) + 1
    local showing = f.showing
    f.text:SetText(string.format(def.text or "%s", textArg1 or "", textArg2 or ""))
    f.button1:SetText(def.button1 or OKAY or "OK")
    f.button2:SetText(def.button2 or CANCEL or "Cancel")
    f.button3:SetShown(def.button3 ~= nil)
    if def.button3 then f.button3:SetText(def.button3) end
    local rowY = def.button3 and 40 or 12
    f.button1:ClearAllPoints()
    f.button1:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -4, rowY)
    f.button2:ClearAllPoints()
    f.button2:SetPoint("BOTTOMLEFT", f, "BOTTOM", 4, rowY)
    f.editBox:SetShown(def.hasEditBox and true or false)
    f.editBox:ClearAllPoints()
    f.editBox:SetPoint("BOTTOM", 0, rowY + 32)
    f.editBox:SetMaxLetters(def.maxLetters or 0)
    f.editBox:SetText("")
    f:SetHeight((f.text:GetStringHeight() or 14) - f.contentTop + 24 + (def.hasEditBox and 36 or 0) + rowY + 22)
    f:Show()
    if def.hasEditBox then f.editBox:SetFocus() end
    if def.OnShow then self:SafeCall(def.OnShow, f, data) end
    if (def.timeout or 0) > 0 then
        C_Timer.After(def.timeout, function()
            if f.showing == showing and f:IsShown() then f:Hide() end
        end)
    end
    return f
end
