----------------------------------------------------------------------
-- Guild OS - One-click rank buttons (ADR-0068)
-- The Promote, Demote and Remove buttons of the Officers' Room's member
-- rows (Suggestions, Ranks, Inactivity) act in one click. There is ONE
-- secure button for every rank change the addon runs: Bulk actions' Next
-- (UI/BulkPanel.lua, GuildOS.BulkNext, ADR-0038). A preset's queue borrows
-- it on its row (#584); a member row borrows it the same way, lent over
-- the row's own button (its "face") while the pointer is on it, so the
-- officer's click lands on the secure button and runs the game's own
-- /gpromote, /gdemote or /gremove for that member: one rank change per
-- hardware click, never a batch. Visual only: the line, the checks and
-- what the roster then shows are GuildOS.GuildManager's (Rule 10).
--
-- A queue is never interrupted: while a Bulk or preset queue waits for a
-- press, the rows do not take the button; their faces are off and say why.
--
-- Combat: a protected button's parent and attributes are refused in combat.
-- The loan ends as combat starts (BulkNext's own handler), the faces show
-- disabled with the reason in their tooltip, and they come back after.
--
-- Remove keeps a confirmation: the face's first click lends the button at
-- the face's right as "Confirm" for a few seconds; only that click removes.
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
local function BN() return GuildOS.BulkNext end
local function inCombat() return GuildOS.Compat.InCombat() end
local COMBAT_WHY = "The game locks this button in combat. Try again when the fight ends."
local QUEUE_WHY = "A bulk queue is waiting for its Next. Finish or stop it first."

-- Whether a queue (Bulk actions' or a preset's) holds the one button now.
local function queueHolds()
    local B = BN()
    if B and B.Borrowed() and not B.Owner() then return true end
    local BA = GuildOS.BulkActions
    return BA and BA.Busy and BA:Busy() or false
end

-- The face holds the button now.
local function holds(face)
    local B = BN()
    return B and B.Borrowed() == face and B.Owner() ~= nil
end

-- Give the button back (out of combat; in combat BulkNext's handler already took it back).
local function giveBack(face)
    local st = face.__rank
    if st then st.confirming = nil end
    local B = BN()
    if B and B.Borrowed() == face then B.Release(face) end
    face:SetAlpha(1)
end

-- What the button does while this face holds it: the row's member, checked again on the click (GuildManager).
local function ownerOf(face)
    local st = face.__rank
    return {
        confirm = st.confirming ~= nil,
        label = st.confirming and L["Confirm"] or (face.label and face.label:GetText()) or "",
        variant = st.confirming and "danger" or (face.variant or "secondary"),
        arm = function(down)
            local m = st.member
            return m and GM():ArmRow(st.action, m.fullName, m.rankIndex, down) or nil
        end,
        after = function(down)
            GM():AfterRowClick(down)
            if GuildOS.Compat.SecureClickActs(down) and not inCombat() then giveBack(face) end
        end,
    }
end

-- Lend the button over `face` (or at its right, for a removal's Confirm). Out of combat only.
local function lend(face)
    local st = face.__rank
    if inCombat() or not (st and st.member) or not face:IsShown() or not face:IsEnabled() then return false end
    if not GM():RowSecure(st.action) or queueHolds() then return false end
    local B = BN()
    if not (B and B.Lend(face, ownerOf(face))) then return false end
    if not st.confirming then face:SetAlpha(0) end
    return true
end

-- The face's own click: a removal's first click asks for the confirmation (the secure Confirm, for CONFIRM_FOR
-- seconds); where the row cannot run the line, the member goes to the Bulk actions queue as before. A promotion or
-- demotion that reaches the face (the button could not be lent: no pointer event, a queue) runs nothing by itself.
local function onFaceClick(face)
    local st = face.__rank
    local m = st and st.member
    if not m or inCombat() then return end
    if not GM():RowSecure(st.action) then
        GM():QueueRankAction(st.action, m.fullName, m.key)
        GM():RefreshUI()
        return
    end
    if queueHolds() then
        GuildOS:Print(L[QUEUE_WHY])
        return
    end
    if st.confirm then
        st.confirming = m.fullName
        if not lend(face) then st.confirming = nil return end
        if st.onConfirm then GuildOS:SafeCall(st.onConfirm, true) end
        GuildOS.Compat.After(CONFIRM_FOR, function()
            if st.confirming == m.fullName and not inCombat() then
                giveBack(face)
                if st.onConfirm then GuildOS:SafeCall(st.onConfirm, false) end
            end
        end)
    elseif lend(face) then
        -- The pointer was on the face without an OnEnter (a reused row): the next click is the secure one.
        GuildOS:Print(L["Click again: the game runs the change on this click."])
    end
end

-- The shared button's OnLeave: a row's loan (not a removal waiting for its Confirm) ends when the pointer leaves.
local leaveHooked
local function hookLeave()
    if leaveHooked then return end
    local B = BN()
    local b = B and B.Button()
    if not b then return end
    leaveHooked = true
    b:HookScript("OnLeave", function()
        local face = B.Borrowed()
        local st = face and face.__rank
        if B.Owner() and st and not st.confirming and not inCombat() then giveBack(face) end
    end)
end

--- Make `face` (a row's button) a one-click `action` ("promote", "demote", "remove") button. `onConfirm`, for a
--- removal: called with true when the row asks for the confirmation and false when it lapses (the row says so).
--- Returns the face. Its OnClick is this module's from now on.
function RankButtons:Attach(face, action, onConfirm)
    face.__rank = { action = action, confirm = action == "remove", onConfirm = onConfirm }
    face:SetScript("OnClick", onFaceClick)
    -- A promotion or demotion borrows the one button as the pointer comes onto the face: the click is then on it.
    if action ~= "remove" then
        face:HookScript("OnEnter", function(self)
            hookLeave()
            if not holds(self) then lend(self) end
        end)
    end
    -- BulkNext ends a loan as combat starts: the face shows again.
    face.__rankReleased = function()
        local st = face.__rank
        if st then st.confirming = nil end
        face:SetAlpha(1)
    end
    faces[#faces + 1] = face
    return face
end

--- Fill `face` for member `m` ({ fullName, key, rankIndex, name }), after the row set whether the face is shown.
--- In combat, or while a queue waits for its Next, the face is disabled and its tooltip says why. A reused row that
--- held the button gives it back when its member changes.
function RankButtons:Set(face, m)
    local st = face.__rank
    if not st then return end
    local was = st.member and st.member.fullName
    st.member = m
    if inCombat() then
        face:Disable()
        UI:SetDisabledReason(face, L[COMBAT_WHY])
        return
    end
    if was ~= (m and m.fullName) or not (m and face:IsShown()) then
        if holds(face) or (BN() and BN().Borrowed() == face) then giveBack(face) end
        st.confirming = nil
    end
    if GM():RowSecure(st.action) and queueHolds() then
        face:Disable()
        UI:SetDisabledReason(face, L[QUEUE_WHY])
        face:SetAlpha(1)
        return
    end
    face:Enable()
    UI:SetDisabledReason(face, nil)
    if not holds(face) then face:SetAlpha(1) end
end

--- Whether `face`'s removal waits for its Confirm click now.
function RankButtons:Confirming(face)
    local st = face and face.__rank
    return st ~= nil and st.confirming ~= nil
end

--- The face that holds the one button now, or nil (tools/one-click-rank.lua).
function RankButtons:Holder()
    local B = BN()
    return B and B.Owner() and B.Borrowed() or nil
end

-- Combat: the faces say why they are off; after the fight they are filled again with their members.
local combat = CreateFrame("Frame")
GuildOS.Compat.RegisterEvent(combat, "PLAYER_REGEN_DISABLED")
GuildOS.Compat.RegisterEvent(combat, "PLAYER_REGEN_ENABLED")
combat:SetScript("OnEvent", function(_, event)
    for _, face in ipairs(faces) do
        if event == "PLAYER_REGEN_DISABLED" then
            local st = face.__rank
            if st then st.confirming = nil end
            face:SetAlpha(1)
            face:Disable()
            UI:SetDisabledReason(face, L[COMBAT_WHY])
        else
            GuildOS:SafeCall(RankButtons.Set, RankButtons, face, face.__rank.member)
        end
    end
end)
RankButtons._combat = combat   -- tools/one-click-rank.lua
