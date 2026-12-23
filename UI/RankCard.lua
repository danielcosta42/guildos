----------------------------------------------------------------------
-- Guild OS - The roster menu's rank card (issue #506)
-- "Promote one rank..." / "Demote one rank..." in the roster's right-click
-- menu open this small card at the cursor: the member, their rank now and
-- the rank they go to, and one button that makes the change on its click.
-- The game takes a rank change from an addon only through a secure button
-- clicked by the player (ADR-0038), never from a menu line (the game's
-- Menu draws its own buttons), so the card's button is a one-click rank
-- face (UI/RankButtons.lua, ADR-0068): the Officers' Room rows' way, the
-- shared secure button lent over it. It runs the game's own /gpromote or
-- /gdemote for that one member, WoW: Forever included.
--
-- Where the client cannot run the line, the face queues the member in Bulk
-- actions as before. Visual only: the step, the checks and what the roster
-- then shows are GuildOS.GuildManager's (Rule 10).
----------------------------------------------------------------------
local UI = GuildOS.UI
local L = GuildOS.L

local RankCard = {}
GuildOS.RankCard = RankCard

local CARD_W = 300
local BTN_W, BTN_H = 120, 24   -- the hit area: at least 24 px tall (the addon's floor)
local CANCEL_W = 90
local POLL = 0.25              -- seconds between reads of the row's state while the card is open (reads only)

local card
local step      -- GuildManager:MenuRankStep's, on screen now
local said      -- the status text on the card now (said once, not at each read)
local closing   -- a close is on its way (the change is done)

local function GM() return GuildOS.GuildManager end

local function build()
    if card then return card end
    local Kit = GuildOS.Kit
    local SP = UI.SP
    local f = Kit:Float("", {
        name = "GuildOSRankCard", width = CARD_W, strata = "FULLSCREEN_DIALOG",
        height = Kit.HEADER_H + 8 + 18 + 6 + 28 + SP.FIELD_GAP + BTN_H + 12,
        onClose = function(fr) fr:Hide() end,
    })
    local inner = CARD_W - 2 * Kit.PAD
    -- The ranks: from, an arrow, to; the rank they reach in the strong ink.
    f.ranksFS = UI:CreateText(f.body, "", 13)
    f.ranksFS:SetPoint("TOPLEFT", 0, -2)
    f.ranksFS:SetJustifyH("LEFT")
    f.ranksFS:SetWidth(inner)
    -- What the click does, or (after it) what the roster shows: never the colour alone (Helpers' status line).
    f.hintFS = UI:CreateText(f.body, "", UI.SP.META)
    f.hintFS:SetPoint("TOPLEFT", f.ranksFS, "BOTTOMLEFT", 0, -6)
    f.hintFS:SetJustifyH("LEFT")
    f.hintFS:SetWidth(inner)
    f.hintFS:SetWordWrap(true)
    f.status = UI:CreateStatusLine(f.body)
    f.status:SetPoint("TOPLEFT", f.ranksFS, "BOTTOMLEFT", 0, -6)
    f.status:SetWidth(inner)

    -- The action first, Cancel at its right (every dialog's order, specs/safe-dialogs), 8 px apart.
    f.cancel = UI:CreateButton(f.body, CANCEL or L["Cancel"], CANCEL_W, BTN_H)
    f.cancel:SetPoint("BOTTOMRIGHT", 0, 0)
    f.cancel:SetScript("OnClick", function() f:Hide() end)
    f.act = UI:CreateButton(f.body, "", BTN_W, BTN_H)
    f.act:SetPoint("BOTTOMRIGHT", -(CANCEL_W + 8), 0)
    UI:SetButtonVariant(f.act, "primary")
    -- Two faces, one per action: a face keeps the action it was attached with.
    f.faces = {}

    local since = 0
    f:SetScript("OnUpdate", function(self, elapsed)
        since = since + (elapsed or 0)
        if since < POLL then return end
        since = 0
        RankCard:Refresh()
    end)
    f:HookScript("OnHide", function()
        -- Gives the shared button back (RankButtons:Set with no member, out of combat).
        for _, face in pairs(f.faces) do GuildOS:SafeCall(GuildOS.RankButtons.Set, GuildOS.RankButtons, face, nil) end
        step = nil
    end)
    card = f
    return f
end

-- The face for `action`: the card's action button the first time, a twin at the same place for the other action.
local function faceFor(f, action)
    local face = f.faces[action]
    if face then return face end
    if next(f.faces) == nil then
        face = f.act
    else
        face = UI:CreateButton(f.body, "", BTN_W, BTN_H)
        face:SetPoint("BOTTOMRIGHT", -(CANCEL_W + 8), 0)
        UI:SetButtonVariant(face, "primary")
    end
    GuildOS.RankButtons:Attach(face, action)
    f.faces[action] = face
    return face
end

--- Open the card on `s` (GuildManager:MenuRankStep's) at the cursor. True when it opened.
function RankCard:Show(s)
    if type(s) ~= "table" or not GuildOS.RankButtons then return false end
    local f = build()
    step = s
    local promote = s.action == "promote"
    f:SetTitle(string.format(promote and L["Promote %s?"] or L["Demote %s?"], s.name or "?"))
    local C = GuildOS.Colors
    local hex = string.format("|cff%02x%02x%02x", math.floor(C.gold2.r * 255 + 0.5), math.floor(C.gold2.g * 255 + 0.5),
        math.floor(C.gold2.b * 255 + 0.5))
    f.ranksFS:SetText(GM():GetRankName(s.from) .. "  \226\134\146  " .. hex .. GM():GetRankName(s.to) .. "|r")
    f.hintFS:SetText(L["One click: the game makes the change at once."])
    f.hintFS:SetTextColor(C.textSoft.r, C.textSoft.g, C.textSoft.b)
    f.status:Clear()
    said = nil
    for action, face in pairs(f.faces) do face:SetShown(action == s.action) end
    local face = faceFor(f, s.action)
    face:Show()
    face.label:SetText(promote and L["Promote"] or L["Demote"])
    -- At the cursor, never with its button under it (a double click on the menu line must not promote):
    -- hanging from just above the cursor, or, too near the bottom of the screen for that (the clamp would push the
    -- card up over the cursor), standing 20 px above it.
    f.cancel.label:SetText(CANCEL or L["Cancel"])
    f:ClearAllPoints()
    f:SetPoint(RankCard.Anchor(f:GetHeight() or 0))

    f:Show()
    GuildOS.RankButtons:Set(face, { fullName = s.fullName, key = s.key, rankIndex = s.from, name = s.name })
    self:Refresh()
    return true
end

--- Where the card goes for the cursor now: SetPoint's arguments. Pure but for the cursor and the scale.
function RankCard.Anchor(height)
    local cx, cy = 0, 0
    if GetCursorPosition then cx, cy = GetCursorPosition() end
    local scale = (UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
    local x, y = cx / scale - 20, cy / scale
    if y < (tonumber(height) or 0) + 20 then
        return "BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, y + 20
    end
    return "TOPLEFT", UIParent, "BOTTOMLEFT", x, y + 20
end

--- Read the row's state again (sent, done, not confirmed) and say it; done, the card closes a moment later.
function RankCard:Refresh()
    local f = card
    if not (f and f:IsShown() and step) then return end
    local face = f.faces[step.action]
    local text, kind = GM():RowStatus(step.fullName)
    if not text then
        f.hintFS:Show()
        return
    end
    f.hintFS:Hide()
    if said ~= text then
        said = text
        if kind == "green" then f.status:Ok(text, true)
        elseif kind == "red" then f.status:Fail(text, true)
        else f.status:Say(text, true) end
    end
    -- Sent or done: one click per member, never a second line before the roster answers.
    if face and GM():RowBusy(step.fullName) and not GuildOS.Compat.InCombat() then
        face:Disable()
        UI:SetDisabledReason(face, text)
    end
    -- With the result in, nothing is left to cancel: the second button only closes the card.
    f.cancel.label:SetText(L["Close"])
    if kind == "green" and not closing then
        closing = step
        GuildOS.Compat.After(GM().ROW_DONE_SHOWN, function()
            local mine = closing
            closing = nil
            -- Only the card it was for: a card opened since on another member stays.
            if f:IsShown() and step == mine then f:Hide() end
        end)
    end
end

--- Whether the card is open, and on which step (tools/roster-rank-card.lua).
function RankCard:Step()
    return card and card:IsShown() and step or nil
end

function RankCard:Frame() return card end
