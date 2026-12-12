----------------------------------------------------------------------
-- Guild OS - One-click rank buttons (ADR-0068)
-- The Promote, Demote and Remove buttons of the Officers' Room's member
-- rows (Suggestions, Ranks, Inactivity) act in one click: over the row's
-- own button (its "face", a Forms:SmallButton or UI:CreateButton) lies a
-- secure action button drawn the same way, whose click runs the game's own
-- /gpromote, /gdemote or /gremove for that member, as Bulk actions' Next
-- does (ADR-0038). Visual only: the line, the checks and what the roster
-- then shows are GuildOS.GuildManager's (Rule 10).
--
-- Combat: a protected button's attributes, size and parent are refused in
-- combat, and a window holding one could not be hidden then. So the secure
-- button is made, docked and given its line out of combat only; it leaves
-- every row on PLAYER_REGEN_DISABLED (just before the lockdown), the face
-- shows disabled with the reason in its tooltip, and the rows dock again on
-- PLAYER_REGEN_ENABLED. A row reused for another member gets its line again.
--
-- Remove keeps a confirmation: the face's first click turns the row's button
-- into the secure "Confirm" for a few seconds; only that click removes.
-- Where the client cannot run the line (GuildManager:RowSecure), the face
-- queues the member in Bulk actions as before.
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local UI = GuildOS.UI
local L = GuildOS.L

local RankButtons = {}
GuildOS.RankButtons = RankButtons

local CONFIRM_FOR = 6   -- seconds the removal's Confirm waits for its click before it turns back into Remove

local faces = {}        -- every face attached, in order: the combat handler walks them

local function GM() return GuildOS.GuildManager end
local function inCombat() return GuildOS.Compat.InCombat() end

-- Take the secure button off its row: parented to UIParent, hidden, no line. Out of combat only (the handler of
-- PLAYER_REGEN_DISABLED runs just before the lockdown).
local function undock(face)
    local st = face.__rank
    local sec = st and st.secure
    if sec then
        GuildOS.Compat.SetSecureMacro(sec, "")
        sec:Hide()
        sec:ClearAllPoints()
        sec:SetParent(UIParent)
    end
    if st then st.confirming = nil end
    face:SetAlpha(1)
end

-- The secure twin of `face`, made the first time it is docked (never in combat).
local function secureOf(face)
    local st = face.__rank
    if st.secure then return st.secure end
    local parent = face:GetParent()
    local sec = UI:CreateButton(parent, st.confirm and L["Confirm"] or (face.label and face.label:GetText()) or "",
        math.max(20, face:GetWidth() or 40), math.max(16, face:GetHeight() or 20), nil, "SecureActionButtonTemplate")
    UI:SetButtonVariant(sec, st.confirm and "danger" or (face.variant or "secondary"))
    if st.confirm then sec:SetWidth(math.ceil(sec.label:GetStringWidth() or 40) + 16) end
    sec.__face = face
    sec:Hide()
    GuildOS.Compat.SecureClicks(sec)
    GuildOS.Compat.SetSecureMacro(sec, "")
    -- The line of this click only, after the checks (GuildManager:ArmRow); the game runs it; then it is cleared.
    sec:SetScript("PreClick", function(self, _, down)
        local s = self.__face.__rank
        local m = s and s.member
        local line = m and GM():ArmRow(s.action, m.fullName, m.rankIndex, down) or nil
        GuildOS.Compat.SetSecureMacro(self, line or "")
    end)
    sec:SetScript("PostClick", function(self, _, down)
        GuildOS.Compat.SetSecureMacro(self, "")
        GuildOS:SafeCall(GM().AfterRowClick, GM(), down)
    end)
    st.secure = sec
    return sec
end

-- Lay the secure button over the face (or, for a removal's confirmation, at the face's right) with the line of
-- the row's member. Out of combat only.
local function dock(face)
    local st = face.__rank
    if inCombat() or not st.member then return end
    local sec = secureOf(face)
    sec:SetParent(face:GetParent())
    sec:ClearAllPoints()
    if st.confirm then
        sec:SetPoint("RIGHT", face, "RIGHT", 0, 0)
        sec:SetHeight(face:GetHeight() or 20)
    else
        sec:SetAllPoints(face)
    end
    sec:SetFrameLevel((face:GetFrameLevel() or 1) + 3)
    GuildOS.Compat.SetSecureMacro(sec, GM():RowLine(st.action, st.member.fullName))
    sec:Show()
    face:SetAlpha(0)
end

-- The face's own click: a removal's first click asks for the confirmation (the secure Confirm, for CONFIRM_FOR
-- seconds); where the row cannot run the line, the member goes to the Bulk actions queue as before.
local function onFaceClick(face)
    local st = face.__rank
    local m = st and st.member
    if not m or inCombat() then return end
    if not GM():RowSecure(st.action) then
        GM():QueueRankAction(st.action, m.fullName, m.key)
        GM():RefreshUI()
        return
    end
    if st.confirm then
        st.confirming = m.fullName
        dock(face)
        if st.onConfirm then GuildOS:SafeCall(st.onConfirm, true) end
        GuildOS.Compat.After(CONFIRM_FOR, function()
            if st.confirming == m.fullName and not inCombat() then
                undock(face)
                if st.onConfirm then GuildOS:SafeCall(st.onConfirm, false) end
            end
        end)
    end
end

--- Make `face` (a row's button) a one-click `action` ("promote", "demote", "remove") button. `onConfirm`, for a
--- removal: called with true when the row asks for the confirmation and false when it lapses (the row says so).
--- Returns the face. Its OnClick is this module's from now on.
function RankButtons:Attach(face, action, onConfirm)
    face.__rank = { action = action, confirm = action == "remove", onConfirm = onConfirm }
    face:SetScript("OnClick", onFaceClick)
    faces[#faces + 1] = face
    return face
end

--- Fill `face` for member `m` ({ fullName, key, rankIndex, name }), after the row set whether the face is shown.
--- Out of combat the secure button lies over it with this member's line (set again on every refresh, as rows are
--- reused); in combat the face is disabled and its tooltip says why.
function RankButtons:Set(face, m)
    local st = face.__rank
    if not st then return end
    local was = st.member and st.member.fullName
    st.member = m
    if inCombat() then
        face:Disable()
        UI:SetDisabledReason(face, L["The game locks this button in combat. Try again when the fight ends."])
        return
    end
    face:Enable()
    UI:SetDisabledReason(face, nil)
    if not (m and face:IsShown()) or not GM():RowSecure(st.action) then
        undock(face)
        return
    end
    if st.confirm then
        -- The confirmation holds only for the member it was asked for.
        if st.confirming and st.confirming == m.fullName and was == m.fullName then dock(face) else undock(face) end
        return
    end
    dock(face)
end

--- Whether `face`'s removal waits for its Confirm click now.
function RankButtons:Confirming(face)
    local st = face and face.__rank
    return st ~= nil and st.confirming ~= nil
end

-- Combat: every secure button leaves its row just before the lockdown, and the faces say why they are off; after
-- the fight the rows dock again with their members' lines.
local combat = CreateFrame("Frame")
GuildOS.Compat.RegisterEvent(combat, "PLAYER_REGEN_DISABLED")
GuildOS.Compat.RegisterEvent(combat, "PLAYER_REGEN_ENABLED")
combat:SetScript("OnEvent", function(_, event)
    for _, face in ipairs(faces) do
        if event == "PLAYER_REGEN_DISABLED" then
            undock(face)
            face:Disable()
            UI:SetDisabledReason(face, L["The game locks this button in combat. Try again when the fight ends."])
        else
            GuildOS:SafeCall(RankButtons.Set, RankButtons, face, face.__rank.member)
        end
    end
end)
RankButtons._combat = combat   -- tools/one-click-rank.lua
