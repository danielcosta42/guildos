----------------------------------------------------------------------
-- Guild OS - Bulk actions: the copy box (WoW: Forever; ADR-0046)
-- Where the game takes the rank line only typed by the officer (WoW:
-- Forever, or after a blocked click of Next), a small movable window shows
-- the current member (class colour), the action, where the queue is, and
-- the exact line selected in a box: Ctrl+C, Enter, Ctrl+V, Enter. When the
-- roster shows the change, GuildOS.BulkActions moves it on to the next
-- member by itself and the line is selected again.
--
-- The addon never sends the line and never writes it into the chat box:
-- an addon-filled chat box ran /gdemote from a tainted path and the game
-- refused it (ADDON_ACTION_FORBIDDEN, measured on Forever). Clicking the
-- box only focuses and selects it. Visual layout only: which member, which
-- line and when to move on are BulkActions' (Rule 10).
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local UI = GuildOS.UI
local L = GuildOS.L
local BA = GuildOS.BulkActions

local BOX_W = 380
local BTN_H = 22

local win
local current      -- the step on screen (BulkActions:BoxStep's), or nil
local inCombat = false
local quiet = false  -- a hide of our own (the queue through, a fight): not the officer closing it

local function hideQuiet()
    if not (win and win:IsShown()) then return end
    quiet = true
    win:Hide()
    quiet = false
end

-- Select the line in the box, focused, ready for Ctrl+C.
local function selectLine(f)
    if not (f and f:IsShown()) then return end
    f.box:SetFocus()
    f.box:HighlightText()
end

local function build()
    if win then return win end
    local Kit = GuildOS.Kit
    local SP = UI.SP
    local f = Kit:Float(L["Bulk actions"], {
        name = "GuildOSBulkCopyBox", width = BOX_W,
        height = Kit.HEADER_H + 8 + 18 + 16 + SP.FIELD_GAP + SP.FIELD + SP.FIELD_GAP + 14 + SP.FIELD_GAP + BTN_H + 12,
        point = { "TOP", 0, -180 },
        onClose = function(fr) fr:Hide() end,
    })
    local inner = BOX_W - 2 * Kit.PAD
    f.nameFS = UI:CreateText(f.body, "", 14)
    f.nameFS:SetPoint("TOPLEFT", 0, -2)
    f.nameFS:SetJustifyH("LEFT")
    f.nameFS:SetWidth(inner)
    f.actFS = UI:CreateText(f.body, "", UI.SP.META)
    f.actFS:SetPoint("TOPLEFT", f.nameFS, "BOTTOMLEFT", 0, -3)
    f.actFS:SetJustifyH("LEFT")
    f.actFS:SetWidth(inner)

    local box = UI:CreateInput(f.body, inner, SP.FIELD)
    box:SetPoint("TOPLEFT", f.actFS, "BOTTOMLEFT", 0, -SP.FIELD_GAP)
    -- Read-only: whatever is typed into it, the line stays the one to copy.
    box:HookScript("OnTextChanged", function(self, userInput)
        if userInput and current and self:GetText() ~= current.line then
            self:SetText(current.line)
            self:HighlightText()
        end
    end)
    -- Back in the box (a click, Copy again, the window clicked): the line is selected again.
    box:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
    box:HookScript("OnMouseUp", function(self) self:HighlightText() end)
    -- Ctrl+C: let go of the focus right after the copy, so the next Enter opens the game's chat box.
    box:HookScript("OnKeyDown", function(self, key)
        if key == "C" and IsControlKeyDown and IsControlKeyDown() then
            GuildOS.Compat.After(0, function() if self:HasFocus() then self:ClearFocus() end end)
        end
    end)
    -- Enter in the box: only lets go (the addon never sends the line), so the next Enter opens the chat box.
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    f.box = box

    f.hintFS = UI:CreateText(f.body, L["Ctrl+C, Enter, Ctrl+V, Enter. The next member comes up once the roster shows it."], UI.SP.META)
    f.hintFS:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -SP.FIELD_GAP)
    f.hintFS:SetJustifyH("LEFT")
    f.hintFS:SetWidth(inner)
    f.hintFS:SetWordWrap(true)

    local copyBtn = UI:CreateButton(f.body, L["Copy again"], 110, BTN_H)
    UI:SetButtonVariant(copyBtn, "primary")
    copyBtn:SetScript("OnClick", function() selectLine(f) end)
    local skipBtn = UI:CreateButton(f.body, L["Skip"], 70, BTN_H)
    skipBtn:SetScript("OnClick", function() if BA then BA:Skip() end end)
    local stopBtn = UI:CreateButton(f.body, L["Stop"], 70, BTN_H)
    stopBtn:SetScript("OnClick", function() if BA then BA:StopBox() end end)
    copyBtn:SetPoint("BOTTOMLEFT", 0, 0)
    skipBtn:SetPoint("LEFT", copyBtn, "RIGHT", 6, 0)
    stopBtn:SetPoint("LEFT", skipBtn, "RIGHT", 6, 0)

    -- The window clicked anywhere, or shown again: the line selected again.
    f:HookScript("OnMouseDown", function() selectLine(f) end)
    f:HookScript("OnShow", function()
        local other = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
        if not other or other == f.box then selectLine(f) end
    end)
    -- Closed by hand (the close, Escape): the member stays as they are; Next opens the box again on them.
    f:HookScript("OnHide", function() if not quiet and BA then BA:HideBox() end end)
    win = f
    return f
end

-- Draw `step` (nil hides). In combat the window stays hidden and comes back after.
local function draw(step)
    current = step
    if not step then
        hideQuiet()
        return
    end
    local f = build()
    local item = step.item
    local cr, cg, cb = GuildOS:GetClassColor(item.class)
    f.nameFS:SetText(item.name or "?")
    f.nameFS:SetTextColor(cr, cg, cb)
    local C = GuildOS.Colors
    f.actFS:SetText(string.format(L["%s, %d of %d"], step.actionText or "", step.pos or 0, step.total or 0)
        .. "  \194\183  " .. (item.rankName or "?"))
    f.actFS:SetTextColor(C.textSoft.r, C.textSoft.g, C.textSoft.b)
    f.hintFS:SetTextColor(C.textSoft.r, C.textSoft.g, C.textSoft.b)
    f.box:SetText(step.line or "")
    if inCombat or GuildOS.Compat.InCombat() then
        hideQuiet()
        return
    end
    f:Show()
    -- Moved on by itself while the officer types in another box (the chat box): never take the focus from it.
    local other = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    if other and other ~= f.box then
        f.box:HighlightText()
        return
    end
    selectLine(f)
end

if BA then BA.boxUI = draw end

-- Combat: out of the way while it lasts, back on the same member after.
local combat = CreateFrame("Frame")
GuildOS.Compat.RegisterEvent(combat, "PLAYER_REGEN_DISABLED")
GuildOS.Compat.RegisterEvent(combat, "PLAYER_REGEN_ENABLED")
combat:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        inCombat = true
        hideQuiet()
    else
        inCombat = false
        if current and BA and BA:BoxOpen() then draw(current) end
    end
end)

-- What tools/bulk-actions.lua reaches of the window.
GuildOS.BulkCopyBox = {
    Frame = function() return win end,
    Current = function() return current end,
}
