----------------------------------------------------------------------
-- Guild OS - Bulk actions panel (issue #420; Leadership > Bulk actions)
-- The rules, the preview of who they pick, and the Next button that acts
-- on one member per click (several a press on WoW: Forever), and its key.
-- Visual layout only: what is picked, the queue and the line each click
-- runs are GuildOS.BulkActions' (Rule 10).
--
-- Next is a secure action button (ADR-0038): its PreClick asks the module
-- for this click's line and sets it, the game runs it, its PostClick clears
-- it. It is made at the first moment out of combat after load (a protected
-- frame's size and backdrop are refused in combat, as after a /reload in a
-- fight), so `/click GuildOSBulkNext` works before the tab is opened, and it
-- leaves the window when combat starts: the game would refuse to hide a
-- window holding a protected button in combat.
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local UI = GuildOS.UI
-- Drawn on a parchment card in the Officers' Room and Settings (specs/salao/fase3.md): the text takes the
-- paper's inks and a class its colour on the paper (UI/Kit.lua); a floating window, the wood's (WOOD).
local Kit = rawget(GuildOS, "Kit")
local C = Kit and Kit.PAPER or GuildOS.Colors
local function classInk(class)
    if Kit then return Kit:ClassInk(class) end
    return GuildOS:GetClassColor(class)
end
local function rule(row) if Kit then Kit:Rule(row) end end
local L = GuildOS.L

local ROW_H = 24
local FIELD_W = 44         -- a numeric rule field
local NAMES_SHOWN = 10     -- names the removal's confirmation lists before "and N more"
local NEXT_W = 220         -- the Next button

GuildOS.Dialogs["GUILDOS_BULK_REMOVE"] = {
    text = "%s",
    -- The verb and how many (issue #596); a removal is the danger one.
    button1 = function(data)
        local n = data and data.shown and #data.shown or 0
        local act = data and data.action or "remove"
        return string.format((act == "promote" and L["Promote %d"]) or (act == "demote" and L["Demote %d"])
            or L["Remove %d"], n)
    end,
    danger = function(data) return (data and data.action or "remove") == "remove" end,
    irreversible = function(data) return (data and data.action or "remove") == "remove" end,
    button2 = L["Cancel"],
    -- Exactly the members the dialog listed, each still checked again before their click. Every action of the
    -- panel asks first, with who (ADR-0066): only that confirmed queue takes several a press on WoW: Forever.
    OnAccept = function(_, data)
        if data and data.preset then   -- a saved preset's Apply or its question (ADR-0070): it runs on the Presets screen
            if GuildOS.ModPresets:StartSaved(data.preset, data.shown) then GuildOS.UI:OpenWindow("management", "presets") end
        elseif data and GuildOS.BulkActions then GuildOS:SafeCall(GuildOS.BulkActions.StartAndSay, GuildOS.BulkActions,
            data.rules, data.action or "remove", true, data.shown) end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    showAlert = true,
    preferredIndex = 3,
}

-- The same question when a preset asks it by itself: Enter goes on to the game, since the officer may be pressing it to
-- chat; and in a dialog of its own, never drawn over the one somebody is reading.
do
    local own = {}
    for k, v in pairs(GuildOS.Dialogs["GUILDOS_BULK_REMOVE"]) do own[k] = v end
    own.noEnter = true
    GuildOS.Dialogs["GUILDOS_BULK_ASK"] = own
end

-- The rules on screen kept as a preset (Modules/ModPresets.lua). data = { action, rules, name, done(ok, text) }.
local function savePreset(data, text)
    if not data or text == nil then return end
    local MP = GuildOS.ModPresets
    local at, why = MP:SavePreset(text, data.action, data.rules)
    if at then
        data.done(true, string.format(L["Saved as \"%s\"."], MP:Name(MP:GetPresets()[at])))
    else
        data.done(false, why == "name" and L["Give the preset a name."] or GuildOS.BulkActions:WhyText("rule"))
    end
end
GuildOS.Dialogs["GUILDOS_PRESET_SAVE"] = {
    text = L["Name this preset. The same name replaces the saved one."],
    button1 = L["Save"],
    button2 = L["Cancel"],
    hasEditBox = true, maxLetters = 40,
    OnShow = function(self, data)
        local box = GuildOS.Compat.PopupEditBox(self)
        if box and data and data.name then box:SetText(data.name); box:HighlightText() end
    end,
    OnAccept = function(self, data)
        local box = GuildOS.Compat.PopupEditBox(self)
        savePreset(data, box and box:GetText())
    end,
    EditBoxOnEnterPressed = function(editBox)
        local dialog = editBox:GetParent()
        savePreset(dialog.data, editBox:GetText())
        dialog:Hide()
    end,
    EditBoxOnEscapePressed = function(editBox) editBox:GetParent():Hide() end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

--- The question every bulk action asks before its queue (ADR-0066): how many, who, where to, and what a press does.
--- Its yes starts exactly `live` under the raw rules `raw`; with `preset`, a saved one, as that preset's. `byItself`: a
--- preset asks, nobody clicked.
function GuildOS:AskBulk(raw, act, live, preset, byItself)
    local names = {}
    for i = 1, math.min(NAMES_SHOWN, #live) do names[i] = live[i].name end
    local list = table.concat(names, ", ")
    if #live > NAMES_SHOWN then list = list .. " " .. string.format(L["and %d more"], #live - NAMES_SHOWN) end
    local head = (act == "remove" and L["Remove %d member(s) from the guild:"])
        or (act == "promote" and L["Promote %d member(s):"]) or L["Demote %d member(s):"]
    local target = act ~= "remove" and GuildOS.BulkActions.Rules(raw).target or nil
    if target then
        head = act == "promote" and L["Promote %d member(s) to %s:"] or L["Demote %d member(s) to %s:"]
    end
    local tail
    if GuildOS.Compat.SecureGuildBatch() and #live > 1 then
        tail = L["On this client one press of Next acts on several of them at once. Start?"]
    elseif act == "remove" then
        tail = L["Each removal still takes one click of Next. Start?"]
    else
        tail = L["Each member still takes one click of Next. Start?"]
    end
    if target then tail = L["Each press moves a member one rank; who has further to go is queued again."] .. " " .. tail end
    head = target and string.format(head, #live, GuildOS.GuildManager:GetRankName(target) or "?") or string.format(head, #live)
    if preset then head = string.format(L["Apply preset \"%s\"?"], GuildOS.ModPresets:Name(preset)) .. "\n" .. head end
    return GuildOS:ShowDialog(byItself and "GUILDOS_BULK_ASK" or "GUILDOS_BULK_REMOVE", head .. " " .. list .. "\n\n" .. tail, nil,
        { rules = raw, shown = live, action = act, preset = preset })
end

----------------------------------------------------------------------
-- The Next button
----------------------------------------------------------------------
local nextBtn   -- made by ensure(), out of combat
local function ensure()
    if nextBtn or GuildOS.Compat.InCombat() then return nextBtn end
    nextBtn = UI:CreateButton(UIParent, L["Next"], NEXT_W, 24, "GuildOSBulkNext", "SecureActionButtonTemplate")
    UI:SetButtonVariant(nextBtn, "primary")
    nextBtn:Hide()
    GuildOS.Compat.SecureClicks(nextBtn)
    GuildOS.Compat.SetSecureMacro(nextBtn, "")
    -- The one secure button runs either a queue's next member (Bulk actions, a preset) or, lent to an Officers' Room
    -- row (UI/RankButtons.lua, ADR-0068), that row's member: whoever holds it arms the line of this one click.
    nextBtn:SetScript("PreClick", function(self, _, down)
        local owner = GuildOS.BulkNext and GuildOS.BulkNext.Owner()
        local line
        if owner then line = owner.arm(down) else line = GuildOS.BulkActions and GuildOS.BulkActions:Arm(down) end
        GuildOS.Compat.SetSecureMacro(self, line or "")
    end)
    nextBtn:SetScript("PostClick", function(self, _, down)
        local owner = GuildOS.BulkNext and GuildOS.BulkNext.Owner()
        if owner then
            GuildOS:SafeCall(owner.after, down)
        elseif GuildOS.BulkActions then
            GuildOS:SafeCall(GuildOS.BulkActions.AfterClick, GuildOS.BulkActions, down)
        end
        GuildOS.Compat.SetSecureMacro(self, "")
    end)
    return nextBtn
end
ensure()

-- The button's label (a font string: free to change in combat too).
local function setNextLabel(text)
    if nextBtn then nextBtn.label:SetText(text) end
end

local slot   -- where the panel shows the button, once built
-- A slot on another screen that runs a queue in place (Officers' Room > Presets, #1393): while it holds the button,
-- the button docks there; released, it goes back to the Bulk panel's. The same one secure button either way.
local borrowed
-- A row that borrows the button (UI/RankButtons.lua) brings its own click: { arm(down) -> line, after(down), label,
-- variant, confirm }. nil while a queue (the Bulk panel's or a preset's) holds it, as before.
local owner
local resized   -- a row's loan sized the button to its own: the queue's size comes back at the next dock
local hotkeyOwner, boundKey   -- our own frame holding the key for Next, and the key bound now (syncHotkey)
local function dock()
    local at = borrowed or slot
    if not (ensure() and at) or GuildOS.Compat.InCombat() then return end
    nextBtn:SetParent(owner and at:GetParent() or at)
    nextBtn:ClearAllPoints()
    if owner and owner.confirm then
        -- A removal's Confirm: at the row button's right, as wide as its word.
        nextBtn:SetPoint("RIGHT", at, "RIGHT", 0, 0)
        nextBtn:SetSize(math.ceil(nextBtn.label:GetStringWidth() or 40) + 16, at:GetHeight() or 20)
    elseif owner then
        -- Over the row's own button, the same size: the officer clicks where the button already was.
        nextBtn:SetAllPoints(at)
    else
        if resized then nextBtn:SetSize(NEXT_W, 24); resized = false end
        nextBtn:SetPoint("LEFT", at, "LEFT", 0, 0)
    end
    if owner then resized = true; nextBtn:SetFrameLevel((at:GetFrameLevel() or 1) + 3) end
    nextBtn:Show()
end
local function undock()
    if not nextBtn then return end
    nextBtn:SetParent(UIParent)
    nextBtn:ClearAllPoints()
    nextBtn:Hide()
end
-- The binding's name in Key Bindings, AddOns, Guild OS (Bindings.xml): a key of the player's own for Next, kept
-- with their bindings, beside the override key the panel binds while a queue waits.
_G["BINDING_NAME_CLICK GuildOSBulkNext:LeftButton"] = L["GuildOS: bulk actions' Next"]

-- What the panel and tools/bulk-actions.lua reach of the button: the slot it docks in, the dock itself, the button,
-- and the key bound to it now (nil for none).
GuildOS.BulkNext = {
    SetSlot = function(f) slot = f end,
    Dock = function() dock() end,
    -- Borrow: dock the button in `f` until Release(f) (a slot on the Presets screen). Out of combat only, as Dock.
    Borrow = function(f) borrowed, owner = f, nil; dock() end,
    -- Lend: an Officers' Room row (UI/RankButtons.lua) takes the button over its own, with its own click `o`. Only
    -- when no queue holds it (no queue waits, nothing borrowed) and out of combat: a queue is never interrupted.
    -- Returns true when lent. Release(f) gives it back, with the queue's look again.
    Lend = function(f, o)
        if GuildOS.Compat.InCombat() or not ensure() then return false end
        if borrowed and borrowed ~= f then return false end
        local BA = GuildOS.BulkActions
        if not owner and BA and BA.Busy and BA:Busy() then return false end
        borrowed, owner = f, o
        if o.label then nextBtn.label:SetText(o.label) end
        UI:SetButtonVariant(nextBtn, o.variant or "secondary")
        dock()
        return true
    end,
    Release = function(f)
        if borrowed ~= f then return end
        local lent = owner ~= nil
        borrowed, owner = nil, nil
        if lent and nextBtn then
            UI:SetButtonVariant(nextBtn, "primary")
            setNextLabel(GuildOS.BulkActions and GuildOS.BulkActions.NextLabel and GuildOS.BulkActions:NextLabel() or L["Next"])
        end
        if GuildOS.Compat.InCombat() then return end
        if slot then dock() else undock() end
    end,
    Borrowed = function() return borrowed end,
    Owner = function() return owner end,
    SetLabel = function(text) setNextLabel(text) end,
    Button = function() return nextBtn end,
    BoundKey = function() return boundKey end,
}
-- The key for Next (BulkActions:HotkeyWanted): an override binding held by our own frame while a queue waits for a
-- press, out of combat only. Dropped (ClearOverrideBindings on that frame) when the queue stops or is through, the
-- copy box takes over, the key is turned off, and as combat starts (PLAYER_REGEN_DISABLED comes just before the
-- lockdown); bound again after it. A key press is a hardware event into the secure button, as a click is.
local function syncHotkey()
    local BA = GuildOS.BulkActions
    local want = BA and BA.HotkeyWanted and BA:HotkeyWanted() or nil
    if want == boundKey or GuildOS.Compat.InCombat() then return end
    if boundKey and hotkeyOwner and GuildOS.Compat.ClearOverrides(hotkeyOwner) then boundKey = nil end
    if boundKey then return end
    if want and ensure() then
        hotkeyOwner = hotkeyOwner or CreateFrame("Frame")
        if GuildOS.Compat.SetOverrideClick(hotkeyOwner, want, "GuildOSBulkNext") then boundKey = want end
    end
end
local function dropHotkey()
    if boundKey and hotkeyOwner and GuildOS.Compat.ClearOverrides(hotkeyOwner) then boundKey = nil end
end
if GuildOS.BulkActions then GuildOS.BulkActions.hotkeyUI = syncHotkey end

local combat = CreateFrame("Frame")
GuildOS.Compat.RegisterEvent(combat, "PLAYER_REGEN_DISABLED")
GuildOS.Compat.RegisterEvent(combat, "PLAYER_REGEN_ENABLED")
combat:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        dropHotkey()
        -- A row's loan ends as combat starts (the row says why); a queue's borrow stays, docked again after.
        if owner then
            local f = borrowed
            borrowed, owner = nil, nil
            if nextBtn then UI:SetButtonVariant(nextBtn, "primary") end
            if f and f.__rankReleased then GuildOS:SafeCall(f.__rankReleased) end
        end
        undock()
    else
        dock()
        syncHotkey()
    end
end)

----------------------------------------------------------------------
-- The sub-panel
----------------------------------------------------------------------
local SKIP_TEXT = { left = L["left the guild"], rank = L["rank changed"], rules = L["no longer meets the rules"],
                    name = L["unknown name"], you = L["skipped"] }

local function statusOf(item)
    if item.status == "done" then return L["done"], C.green end
    if item.status == "sent" then return L["sent"], C.warn end
    if item.status == "unconfirmed" then return L["not confirmed, check it"], C.red end
    if item.status == "skipped" then return SKIP_TEXT[item.why] or L["skipped"], C.textDim end
    return L["waiting"], C.silver
end

-- The saved preset the screen opens on at its next redraw.
local toOpen
--- Open a saved preset's rules in the Bulk actions screen, to change and save again.
function GuildOS:EditPreset(preset)
    toOpen = preset
    GuildOS.UI:OpenWindow("management", "bulk")
end

function GuildOS:BuildBulkSub(panel)
    local BA = GuildOS.BulkActions
    if not BA then return nil end
    local action = "promote"
    local preview, previewWhy = nil, nil
    local wantTarget   -- the rank an opened preset moves to, until the ranks are listed
    -- The rules speak of a rank that is gone (or has another number now): { ranks, target }. Nothing starts and nothing
    -- is saved until the officer picks again, since with one rank fewer they would read as other people.
    local lost = {}
    local macroFS_text

    -- Under the card's title ("Bulk actions").
    local Forms = GuildOS.Forms
    local board = UI:CreateBoard(panel, { name = "GuildOSMgmtBulkBoard" })
    local refresh
    -- The rules (the mockup's "Bulk actions" card): the action as pills, the rules as fields above their
    -- boxes, Preview and Start at the card's bottom right.
    local card = board:Card(L["Bulk actions"], { col = 1 })
    card:Note(L["Pick members by rules, then act on one per click of Next: the game lets a rank change or a removal come only from your click."])
    local actBtns, actList = {}, {}
    for _, key in ipairs(BA.ACTIONS) do
        local b = Forms:Pill(card, BA:ActionText(key))
        b:SetScript("OnClick", function()
            action, preview = key, nil
            refresh()
        end)
        actBtns[key] = b
        actList[#actList + 1] = b
    end
    card:Note(L["Action"], { gap = 10 })
    card:Flow(actList, { gap = Forms.LABEL_GAP })
    -- Where a promotion or a demotion goes on to (#732): one rank, or as many steps as it takes to the one picked.
    local targetDD = UI:CreateDropdown(card, 200, 24)
    local targetName   -- the picked rank's name: its number is another rank's once the guild adds or drops one
    targetDD.onSelect = function(_, v)
        lost.target, preview = nil, nil
        targetName = v ~= -1 and GuildOS.GuildManager and GuildOS.GuildManager:GetRankName(v) or nil
        refresh()
    end
    card:Field(L["Move to"], targetDD, { w = 200, shown = function() return action ~= "remove" end })

    local function field(parent)
        local box = UI:CreateInput(parent, FIELD_W, 24, { numeric = true, max = 4, justify = "CENTER" })
        box:SetScript("OnEnterPressed", function(s) s:ClearFocus(); preview = nil; refresh() end)
        return box
    end
    -- From one box to the other ("1 to 70"): two boxes and the word between them, as wide as the field.
    local function range(parent)
        local holder = CreateFrame("Frame", nil, parent)
        holder:SetSize(FIELD_W * 2 + 30, 24)
        local a, b = field(holder), field(holder)
        local to = UI:CreateText(holder, L["to"], 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
        a:SetPoint("LEFT", holder, "LEFT", 0, 0)
        to:SetPoint("LEFT", a, "RIGHT", 6, 0)
        b:SetPoint("LEFT", to, "RIGHT", 6, 0)
        holder:SetScript("OnSizeChanged", function(_, w)
            w = tonumber(w) or 0
            local bw = math.max(30, math.floor((w - 12 - (to:GetStringWidth() or 12)) / 2))
            a:SetWidth(bw); b:SetWidth(bw)
        end)
        holder.min, holder.max, holder.to = a, b, to
        return holder
    end
    local daysBox, seenBox = field(card), field(card)
    card:Pair(Forms:MakeField(card, L["Offline at least"] .. " (" .. L["days"] .. ")", daysBox, { w = 100 }),
              Forms:MakeField(card, L["Seen in the last"] .. " (" .. L["days"] .. ")", seenBox, { w = 100 }))
    -- The guild's ranks as pills, any number of them on (rankPills: the ones the guild has now, set by refresh).
    local rankPills, ranksOn = {}, {}
    card:Note(L["Ranks (any while none is picked)"], { gap = 10 })
    local rankFlow = card:Flow(function() return rankPills end, { gap = Forms.LABEL_GAP })
    local function drawRanks(ranks)
        local names = {}
        for _, r in ipairs(ranks) do names[r.index] = r.name end
        -- A rank the guild took away, or whose number another one has now.
        if #ranks > 0 then
            for r, name in pairs(ranksOn) do if names[r] ~= name then ranksOn[r], lost.ranks, preview = nil, true, nil end end
        end
        for i, r in ipairs(ranks) do
            local b = rankPills[i]
            if not b then
                b = Forms:Pill(rankFlow, "")
                b:SetScript("OnClick", function(s)
                    ranksOn[s.rank] = not ranksOn[s.rank] and s.rankName or nil
                    lost.ranks, preview = nil, nil
                    refresh()
                end)
                rankPills[i] = b
            end
            b.rank, b.rankName = r.index, r.name
            b.label:SetText(r.name)
            Forms:FitPill(b)
            Forms:SetOn(b, ranksOn[r.index] ~= nil)
            b:Show()
        end
        for i = #ranks + 1, #rankPills do rankPills[i]:Hide() end
    end
    local whoDD = UI:CreateDropdown(card, 150, 24)
    whoDD:SetOptions({ { value = "any", text = L["Any"] }, { value = "main", text = L["Main"] }, { value = "alt", text = L["Alt"] } })
    whoDD:SetValue("any")
    whoDD.onSelect = function() preview = nil; refresh() end
    card:Field(L["Characters"], whoDD, { w = 150 })
    local lvl, att = range(card), range(card)
    local lvlMin, lvlMax, attMin, attMax = lvl.min, lvl.max, att.min, att.max
    local attField = Forms:MakeField(card, L["Raid attendance"] .. " (%)", att, { w = 200 })
    card:Pair(Forms:MakeField(card, L["Level"], lvl, { w = 200 }), attField)
    local attParts = { attField }
    -- That attendance over the raid nights of the last days instead of the whole history.
    local recentBox, recentRaidsBox = field(card), field(card)
    card:Pair(Forms:MakeField(card, L["Attendance over the last"] .. " (" .. L["days"] .. ")", recentBox, { w = 100 }),
              Forms:MakeField(card, L["With at least (raids)"], recentRaidsBox, { w = 100 }),
              { shown = function() return BA:HasAttendance() end })
    card:Note(L["Over the last days, a player's linked characters are judged together. To leave alts out, choose Main."],
        { shown = function() return BA:HasAttendance() and GuildOS.RosterMaint ~= nil and GuildOS.RosterMaint:CountAlts() end })
    -- Time in the rank and in the guild (the member history's; specs/salao/manutencao-roster.md).
    local rankDaysBox, tenureBox = field(card), field(card)
    card:Pair(Forms:MakeField(card, L["In the rank at least"] .. " (" .. L["days"] .. ")", rankDaysBox, { w = 100 }),
              Forms:MakeField(card, L["In the guild at least"] .. " (" .. L["days"] .. ")", tenureBox, { w = 100 }))
    -- The key for Next while a queue waits (where the button runs the line; the copy box has none).
    local keyDD = UI:CreateDropdown(card, 120, 24)
    do
        local opts = { { value = BA.HOTKEY_OFF, text = L["Off"] } }
        for _, k in ipairs(BA.HOTKEYS) do opts[#opts + 1] = { value = k, text = k } end
        keyDD:SetOptions(opts)
    end
    keyDD.onSelect = function(_, v) BA:SetHotkey(v) end
    card:Field(L["Key for Next"], keyDD, { w = 120, gap = 10, shown = function() return not BA:Typed() end })
    local noAddon = card:Check(L["Without GuildOS only"])
    noAddon.checkbox.onChanged = function() preview = nil; refresh() end
    -- A removal by days: the player's alts (the Inactivity screen's setting decides whether they count), and the
    -- whole group only once every character of it is inactive.
    local RM = GuildOS.RosterMaint
    local wholeCB = RM and card:Check(L["Remove the whole group only when every character is inactive"],
        L["Each alt group goes out together, and not while any of its characters was seen within the days."],
        { gap = 4, shown = function() return action == "remove" end })
    if wholeCB then
        wholeCB.checkbox.onChanged = function(_, on) RM:SetWholeGroup(on); preview = nil; refresh() end
    end
    local summary = card:Note("")

    local function rules()
        local ranks = {}
        for r in pairs(ranksOn) do ranks[#ranks + 1] = r end
        table.sort(ranks)
        return {
            days = daysBox:GetText(), seenDays = seenBox:GetText(), ranks = ranks, who = whoDD:GetValue(),
            target = action ~= "remove" and targetDD:GetValue() or nil,
            recentDays = recentBox:GetText(), recentRaids = recentRaidsBox:GetText(),
            levelMin = lvlMin:GetText(), levelMax = lvlMax:GetText(),
            attMin = attMin:GetText(), attMax = attMax:GetText(),
            noAddon = noAddon.checkbox:GetChecked() and true or false,
            rankDaysMin = rankDaysBox:GetText(), tenureDaysMin = tenureBox:GetText(),
            countAlts = RM and RM:CountAlts() or nil,
            wholeGroup = (RM and action == "remove" and RM:WholeGroup()) or nil,
        }
    end

    local function picksAgain() return lost.ranks or (lost.target and action ~= "remove") or false end
    local previewBtn = UI:CreateButton(card, L["Preview"], 90, 24)
    local startBtn = UI:CreateButton(card, L["Start"], 90, 24)
    UI:SetButtonVariant(startBtn, "primary")
    local saveBtn = UI:CreateButton(card, L["Save as preset"], 120, 24)
    saveBtn:SetWidth(math.max(120, math.ceil(saveBtn.label:GetStringWidth() or 0) + 24))
    saveBtn:SetShown(GuildOS.ModPresets ~= nil)
    card:Actions({ saveBtn, previewBtn, startBtn })
    -- Why Start did not start, under it (#597), until the next click; a queue through, its summary and, for a rank
    -- change, the way back (ui-ux-pro-max `undo-support`): the same members the other way, one click each again.
    local startResult = card:Status()
    local UNDO = { promote = "demote", demote = "promote" }
    local announced = setmetatable({}, { __mode = "k" })   -- the queues whose end was said
    local function undo(act, keys)
        local ok, why = BA:StartList(act, BA:ListFor(keys))
        if ok then startResult:Clear() else startResult:Fail(BA:WhyText(why == "empty" and "listEmpty" or why)) end
    end
    local function sayDone(q, c)
        if announced[q] then return end
        announced[q] = true
        local text = string.format(L["Bulk actions done: %d done, %d waiting for the roster, %d skipped."],
            c.done, c.sent, c.skipped)
        local back, keys = UNDO[q.action], {}
        for _, it in ipairs(q.items or {}) do
            if it.status == "done" and it.key then keys[#keys + 1] = it.key end
            if it.step then back = nil end   -- somebody moved more than one rank: one step back would not undo it
        end
        if back and #keys > 0 then
            startResult:Ok(text, true, { L["Undo"], function() undo(back, keys) end })
        else
            startResult:Ok(text, true)
        end
    end
    previewBtn:SetScript("OnClick", function()
        preview, previewWhy = BA:Preview(rules(), action)
        refresh()
    end)
    startBtn:SetScript("OnClick", function()
        -- The officer sees how many and who before any queue starts (#420 review; ADR-0066: a promotion too, since
        -- on WoW: Forever one press acts on several of them).
        local act = action
        local live, why = BA:Preview(rules(), act)
        if why or #live == 0 then
            startResult:Fail(BA:WhyText(why or "empty"))
            return
        end
        startResult:Clear()
        GuildOS:AskBulk(rules(), act, live)
    end)
    -- The rules kept as a preset, under the name of the one being edited when there is one.
    local editing
    saveBtn:SetScript("OnClick", function()
        GuildOS:ShowDialog("GUILDOS_PRESET_SAVE", nil, nil, { action = action, rules = rules(), name = editing,
            done = function(ok, text)
                if ok then startResult:Ok(text) else startResult:Fail(text) end
            end })
    end)
    -- A saved preset opened from the Presets screen (GuildOS:EditPreset): its rules in the fields.
    local function open(preset)
        local r, gone = GuildOS.ModPresets.Resolve(preset)
        lost.ranks, lost.target = gone and gone.ranks, gone and gone.target
        action, preview, editing = preset.action, nil, preset.name
        for box, v in pairs({ [daysBox] = r.days or "", [seenBox] = r.seenDays or "", [lvlMin] = r.levelMin or "",
            [lvlMax] = r.levelMax or "", [attMin] = r.attMin or "", [attMax] = r.attMax or "", [recentBox] = r.recentDays or "",
            [recentRaidsBox] = r.recentRaids or "", [rankDaysBox] = r.rankDaysMin or "", [tenureBox] = r.tenureDaysMin or "" }) do
            box:SetText(tostring(v))
        end
        for k in pairs(ranksOn) do ranksOn[k] = nil end
        for _, rank in ipairs(r.ranks or { r.rank }) do ranksOn[rank] = GuildOS.GuildManager:GetRankName(rank) end
        whoDD:SetValue(r.who or "any")
        wantTarget = r.target or -1
        noAddon.checkbox:SetChecked(r.noAddon == true)
        startResult:Clear()
    end

    -- The queue (the mockup's message line): Next (the secure button, docked here), where it is, Retry, Skip
    -- and Stop, the macro's line, then the members: the preview's or the queue's.
    local qcard = board:Card(L["Members"], { col = 2, fill = true })
    local qrow = CreateFrame("Frame", nil, qcard)
    qrow:SetSize(1, 24)
    slot = CreateFrame("Frame", nil, qrow)
    slot:SetSize(NEXT_W, 24)
    slot:SetPoint("TOPLEFT", qrow, "TOPLEFT", 0, 0)
    local queueFS = UI:CreateText(qrow, "", 11, C.text.r, C.text.g, C.text.b)
    queueFS:SetJustifyH("LEFT")
    queueFS:SetWordWrap(true)
    qcard:Add(qrow, { place = function(_, w)
        local beside = w >= NEXT_W + 160
        queueFS:ClearAllPoints()
        if beside then
            queueFS:SetPoint("TOPLEFT", slot, "TOPRIGHT", 12, -5)
            queueFS:SetWidth(w - NEXT_W - 12)
        else
            queueFS:SetPoint("TOPLEFT", slot, "BOTTOMLEFT", 0, -6)
            queueFS:SetWidth(w)
        end
        local th = math.ceil(queueFS:GetStringHeight() or 14)
        local h = beside and math.max(24, th + 5) or (24 + 6 + th)
        qrow:SetSize(math.max(1, w), h)
        return h
    end })
    local retryBtn = UI:CreateButton(qcard, L["Retry"], 110, 22)
    retryBtn:SetScript("OnClick", function() BA:RetryUnconfirmed() end)
    retryBtn:Hide()
    local skipBtn = UI:CreateButton(qcard, L["Skip"], 70, 22)
    skipBtn:SetScript("OnClick", function() BA:Skip() end)
    local stopBtn = UI:CreateButton(qcard, L["Stop"], 70, 22)
    stopBtn:SetScript("OnClick", function() BA:Stop() end)
    qcard:Flow({ retryBtn, skipBtn, stopBtn }, { shown = function() return stopBtn:IsShown() end })
    local macroFS = qcard:Note("", { size = UI.SP.META, shown = function() return (macroFS_text or "") ~= "" end })
    -- Where the line is typed (WoW: Forever): the queue marked beside the game's own guild panel's rows, for an
    -- officer who would rather click its Promote / Demote / Remove (opt-in; UI/BulkGuildMarks.lua, ADR-0046).
    local marksCB = qcard:Check(L["Mark the queue in the game's guild panel"],
        L["While the game's guild panel is open, each queued member's row gets a GuildOS label: the action, done, and the next one. Tick the game's Show Offline Members to see the offline ones."],
        { gap = 6, shown = function()
            local GM = GuildOS.BulkGuildMarks
            return BA:Queue() ~= nil and BA:Typed() and (GM == nil or GM.Supported == nil or GM.Supported())
        end })
    marksCB.checkbox.onChanged = function(_, on) BA:SetGuildMarks(on) end
    dock()

    local listHolder = qcard:Body(ROW_H * 4, { gap = 10 })
    local empty = UI:CreateText(listHolder, "", 11, C.silver.r, C.silver.g, C.silver.b)
    empty:SetPoint("TOPLEFT", 0, -4)
    local function createRow(parent)
        local row = CreateFrame("Frame", nil, parent, "BackdropTemplate")
        row:SetHeight(ROW_H)
        row:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8" })
        rule(row)
        row.nameFS = UI:CreateText(row, "", 11)
        row.nameFS:SetPoint("LEFT", 8, 0)
        row.rankFS = UI:CreateText(row, "", UI.SP.META, C.silver.r, C.silver.g, C.silver.b)
        row.rankFS:SetPoint("LEFT", 170, 0)
        row.lvlFS = UI:CreateText(row, "", UI.SP.META, C.textDim.r, C.textDim.g, C.textDim.b)
        row.lvlFS:SetPoint("LEFT", 310, 0)
        row.detailFS = UI:CreateText(row, "", UI.SP.META, C.textSoft.r, C.textSoft.g, C.textSoft.b)
        row.detailFS:SetPoint("LEFT", 370, 0)
        row.statusFS = UI:CreateText(row, "", UI.SP.META)
        row.statusFS:SetPoint("RIGHT", -8, 0)
        return row
    end
    local function fillRow(row, m, idx)
        local alt = (idx % 2 == 0) and C.row1 or C.row2
        row:SetBackdropColor(alt.r, alt.g, alt.b, alt.a)
        local cr, cg, cb = classInk(m.class)
        row.nameFS:SetText(m.name)
        row.nameFS:SetTextColor(cr, cg, cb)
        row.rankFS:SetText(m.rankName or "?")
        row.lvlFS:SetText(L["Lv "] .. (m.level or 0))
        row.detailFS:SetText(BA.DetailText(m))
        if m.status then
            local text, col = statusOf(m)
            row.statusFS:SetText(text)
            row.statusFS:SetTextColor(col.r, col.g, col.b)
        else
            row.statusFS:SetText("")
        end
    end
    local list = UI.MakeVirtualList(listHolder, "GuildOSMgmtBulkScroll", ROW_H + 2, createRow, fillRow)

    refresh = function()
        -- Docked at every refresh, not only at build and at the end of combat (Discord, thanks Wasabi): a tab
        -- built in combat, or a button made only after it, otherwise waited for a combat edge that never came, and
        -- Next was missing. Out of combat only; it makes the button first if the load could not.
        dock()
        if toOpen then
            local p = toOpen
            toOpen = nil
            open(p)
        end
        for key, b in pairs(actBtns) do Forms:SetOn(b, key == action) end
        -- The ranks, as the roster knows them now; to move to, those under one's own.
        local ranks = GuildOS.GuildManager and GuildOS.GuildManager:GetRanks() or {}
        local mine = BA:Context().myRank
        local opts, known = { { value = -1, text = L["One rank"] } }, false
        for _, r in ipairs(ranks) do
            if mine and r.index > mine then
                opts[#opts + 1] = { value = r.index, text = r.name }
                local want = wantTarget or targetDD:GetValue()
                known = known or (r.index == want and (wantTarget ~= nil or targetName == r.name))
            end
        end
        targetDD:SetOptions(opts)
        if wantTarget then
            targetDD:SetValue(known and wantTarget or -1)
            targetName = known and GuildOS.GuildManager:GetRankName(wantTarget) or nil
            if not known and wantTarget ~= -1 then lost.target = true end
            wantTarget = nil
        elseif not known then
            if targetName and #ranks > 0 then lost.target, preview = true, nil end
            targetDD:SetValue(-1)
            targetName = nil
        end
        drawRanks(ranks)
        if wholeCB then wholeCB.checkbox:SetChecked(RM:WholeGroup()) end
        keyDD:SetValue(BA:HotkeySetting())
        local hasAtt = BA:HasAttendance()
        for _, part in ipairs(attParts) do part:SetShown(hasAtt) end
        if not hasAtt then
            for _, box in ipairs({ attMin, attMax, recentBox, recentRaidsBox }) do box:SetText("") end
        end

        local allowed = BA:Allowed(action)
        for _, b in ipairs({ startBtn, previewBtn }) do
            if allowed and not picksAgain() then b:Enable() else b:Disable() end
        end
        if picksAgain() then saveBtn:Disable() else saveBtn:Enable() end

        local q = BA:Queue()
        if q then
            local c = BA:Counts()
            local item = BA:Focus()
            local pos, total = BA:Progress()
            if not item and c.sent == 0 and c.unconfirmed == 0 then sayDone(q, c)
            elseif startResult.act then startResult:Clear() end   -- another queue started: its Undo is gone
            queueFS:SetText(item and string.format(L["Next: %s (%s), %d of %d"], item.name, item.rankName or "?",
                    pos, total)
                or string.format(L["Bulk actions done: %d done, %d waiting for the roster, %d skipped."],
                    c.done, c.sent, c.skipped))
            setNextLabel(BA:NextLabel())
            local typed = BA:Typed()
            if typed then
                macroFS_text = L["On this client the game takes the line only typed: Next opens a box with it selected to copy."]
            else
                -- The key bound to Next while the queue waits, then the macro (unverified on WoW: Forever, where one
                -- macro may not /click a button that runs another: kept documented, the key is the way there).
                local parts = {}
                local bound = boundKey and GuildOS.Compat.BindingKeyText(boundKey)
                if bound then parts[#parts + 1] = string.format(L["Or press %s."], bound) end
                if GuildOS.Compat.SecureGuildBatch() then
                    parts[#parts + 1] = L["Each press runs as many members as fit, one rank step each; the rest follow as the roster shows the change."]
                end
                local macro = GuildOS.Compat.ClickMacro(BA.BUTTON)
                parts[#parts + 1] = GuildOS.Compat.SecureGuildBatch()
                    and string.format(L["Or a macro with %s (not verified on this client)."], macro)
                    or string.format(L["Or press a macro with %s, one member per press."], macro)
                -- The officer action queue's key does the same step when nothing else waits in it (#449).
                local AQ = GuildOS.ActionQueue
                local key = AQ and AQ:KeyText()
                if key then parts[#parts + 1] = string.format(L["Or press %s."], key) end
                macroFS_text = table.concat(parts, " ")
            end
            macroFS:SetText(macroFS_text)
            skipBtn:SetShown(item ~= nil)
            retryBtn.label:SetText(string.format(L["Retry (%d)"], c.unconfirmed))
            retryBtn:SetShown(c.unconfirmed > 0)
            stopBtn:Show()
            marksCB.checkbox:SetChecked(BA:GuildMarksOn())
            summary:SetText("")
            empty:SetText("")
            list:SetData(q.items)
        else
            queueFS:SetText(L["Preview the rules, then Start."])
            setNextLabel(L["Next"])
            macroFS_text = ""
            macroFS:SetText("")
            skipBtn:Hide()
            retryBtn:Hide()
            stopBtn:Hide()
            if not allowed then
                summary:SetText(BA:WhyText("permission"))
            elseif picksAgain() then
                summary:SetText(lost.ranks and L["A rank these rules named is gone from the guild: pick the ranks again."]
                    or L["The rank to move to is gone from the guild: pick it again."])
            elseif preview then
                -- How many the rules pick of the whole guild, as the roster counts (#597).
                summary:SetText(previewWhy and BA:WhyText(previewWhy)
                    or UI:CountOf(#preview, GetNumGuildMembers() or 0, summary))
            else
                summary:SetText("")
            end
            empty:SetText(preview and #preview == 0 and not previewWhy and BA:WhyText("empty") or "")
            list:SetData(preview or {})
        end
        board:Layout()
    end

    -- Only while it is on screen (memory audit): showing it refreshes it anyway.
    if BA then BA.uiRefresh = function() if panel:IsVisible() then refresh() end end end
    if panel.HookScript then
        panel:HookScript("OnShow", function() dock() end)
        panel:HookScript("OnHide", function() if startResult.act then startResult:Clear() end end)
    end
    return refresh
end
