----------------------------------------------------------------------
-- Guild OS - Points from the raid's list (issue #738, specs/epgp-officer)
-- Opened from Loot › Accounts: the raid with a box on each player, what to do (add or take back, EP or GP; in DKP
-- award or charge), how many points and why, and beside each player chosen what they hold now and would hold after.
-- Nothing moves until the button that says it all is clicked. Visual only: the list, the figures and the entries
-- are GuildOS.Points' (RaidPlayers, PlanMany, AdjustMany), on the pool of the core the Accounts tab shows.
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local C = GuildOS.Colors
local L = GuildOS.L
local UI = GuildOS.UI

local W, H  = 560, 560
local ROW_H = 26
local HIT   = 24
local SETTLE = 0.6        -- seconds the rows let clicks go after they moved by themselves
local OTHER = "__other"   -- the reason the officer types
-- Why a player gets less than asked, beside their figure.
local HELD  = { cap = L["at the cap"], weekly = L["weekly cap"], floor = L["at the lowest"] }

-- What the window can do in each mode, in the order of its buttons.
local ACTIONS = {
    epgp = {
        { key = "addep",  acct = "ep", text = L["Add EP"], unit = "EP" },
        { key = "takeep", acct = "ep", take = true, text = L["Take back EP"], unit = "EP" },
        { key = "addgp",  acct = "gp", text = L["Add GP"], unit = "GP" },
        { key = "takegp", acct = "gp", take = true, text = L["Take back GP"], unit = "GP" },
    },
    dkp = {
        { key = "add",  text = L["Award points"], unit = L["points"] },
        { key = "take", take = true, text = L["Charge points"], unit = L["points"] },
    },
}

local win

local function hintOver(parent, text, field)
    local t = UI:CreateText(parent, text, 11, C.label.r, C.label.g, C.label.b)
    t:SetPoint("BOTTOMLEFT", field, "TOPLEFT", 0, 3)
    return t
end

local function fitWidth(b)
    b:SetWidth(math.ceil(b.label:GetStringWidth() or 60) + 24)
end

-- One player's row: the whole of it is the click, its box says whether they are chosen.
local function rowAt(f, i)
    local row = f.rows[i]
    if row then return row end
    row = CreateFrame("Button", nil, f.child)
    row:SetHeight(ROW_H)
    row.wash = row:CreateTexture(nil, "BACKGROUND")
    row.wash:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.wash:SetAllPoints()
    row.line = UI:CreateSeparator(row)
    row.line:SetPoint("BOTTOMLEFT")
    row.line:SetPoint("BOTTOMRIGHT")
    row.box = UI:CreateCheckbox(row, "", HIT)
    row.box:SetPoint("LEFT", 2, 0)
    row.box:SetWidth(HIT)
    row.name = UI:CreateText(row, "", 13)
    row.name:SetPoint("LEFT", 34, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", -240, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.now = UI:CreateText(row, "", 12, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    row.now:SetPoint("RIGHT", -170, 0)
    row.after = UI:CreateText(row, "", 12)
    row.after:SetPoint("RIGHT", -8, 0)
    local function toggle()
        if GetTime() < (f.settledAt or 0) then f:Preview() return end   -- the rows just moved under the cursor
        f.chosen[row.key] = not f.chosen[row.key] or nil
        f:Preview()
    end
    row:SetScript("OnClick", toggle)
    row.box.checkbox.onChanged = toggle
    function row:Wash()
        local a = (f.chosen[self.key] and 0.12 or 0) + (self.over and 0.06 or 0)
        self.wash:SetVertexColor(C.gold2.r, C.gold2.g, C.gold2.b, a)
    end
    row:SetScript("OnEnter", function(self) self.over = true; self:Wash() end)
    row:SetScript("OnLeave", function(self) self.over = nil; self:Wash() end)
    f.rows[i] = row
    return row
end

local function build()
    local Kit, P = GuildOS.Kit, GuildOS.Points
    local f = Kit:Float(L["Points from the raid"], { name = "GuildOSRaidPoints", width = W, height = H, foot = true })
    local body = f.body
    local inner = W - 2 * Kit.PAD
    f.chosen, f.rows, f.people, f.scope = {}, {}, {}, ""

    -- 1 · What to do: a button an action, the chosen one marked.
    f.actionBar = CreateFrame("Frame", nil, body)
    f.actionBar:SetPoint("TOPLEFT", 0, 0)
    f.actionBar:SetSize(inner, HIT)
    f.actionBtns = {}
    for i = 1, #ACTIONS.epgp do
        local b = UI:CreateButton(f.actionBar, "", 90, HIT)
        UI:SetButtonVariant(b, "chip")
        b:SetScript("OnClick", function(self) f.action = self.action.key; f:Draw() end)
        f.actionBtns[i] = b
    end

    -- 2 · Why, and how many.
    f.reason = UI:CreateDropdown(body, 200, UI.SP.FIELD)
    f.reason.isReason = true
    f.amount = UI:CreateInput(body, 106, UI.SP.FIELD, { numeric = true, max = 6 })
    f.note = UI:CreateInput(body, inner - 322, UI.SP.FIELD, { max = 60, placeholder = L["For example: on time"] })
    hintOver(body, L["Reason"], f.reason)
    hintOver(body, L["Points each"], f.amount)
    f.noteHint = hintOver(body, L["Type the reason"], f.note)
    f.reason.onSelect = function(_, v)
        local r = v ~= OTHER and P:InCore(f.scope, P.GetReason, P, v)
        if r then f.amount:SetText(tostring(r.value or "")) end   -- the reason's own figure, to change if need be
        f:Draw()
    end
    f.amount:HookScript("OnTextChanged", function() f:Preview() end)
    f.note:HookScript("OnTextChanged", function() f:Preview() end)

    -- 3 · Who.
    f.pickBar = CreateFrame("Frame", nil, body)
    f.pickBar:SetSize(inner, HIT)
    local function picker(text, wanted)
        local b = UI:CreateButton(f.pickBar, text, 70, HIT)
        fitWidth(b)
        b:SetScript("OnClick", function()
            for _, p in ipairs(f.people) do f.chosen[p.key] = wanted(p) or nil end
            f:Preview()
        end)
        return b
    end
    f.allBtn = picker(L["Everyone in the raid"], function(p) return not p.left end)
    f.startBtn = picker(L["Here at the start"], function(p) return p.start end)
    f.noneBtn = picker(L["Nobody"], function() return nil end)
    f.count = UI:CreateText(body, "", 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)

    f.head = UI:CreateTableHeader(body)
    f.heads = {}
    for _, key in ipairs({ "name", "now", "after" }) do f.heads[key] = UI:CreateHeaderText(f.head, "", 11) end
    f.heads.name:SetPoint("LEFT", 34, 0)
    f.heads.now:SetPoint("RIGHT", f.head, "RIGHT", -170, 0)
    f.heads.after:SetPoint("RIGHT", f.head, "RIGHT", -8, 0)
    f.scroll, f.child = UI:CreateScrollFrame(body, "GuildOSRaidPointsScroll")
    UI:BindScrollChildWidth(f.scroll, f.child)
    f.empty = UI:CreateText(body, "", 13, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    f.empty:SetJustifyH("CENTER")
    f.empty:SetWidth(inner - 60)
    f.empty:SetPoint("TOP", f.scroll, "TOP", 0, -40)

    -- 4 · What it comes to, and the button that does it.
    f.say = UI:CreateText(f.foot, "", 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    f.say:SetJustifyH("LEFT")
    f.go = UI:CreateButton(f.foot, L["Apply"], 120, UI.SP.FIELD)
    UI:SetButtonVariant(f.go, "primary")

    local function actions()
        local mode = P:InCore(f.scope, P.GetMode, P)
        return ACTIONS[mode] or ACTIONS.dkp, mode == "epgp"
    end
    local function current()
        local list = actions()
        for _, a in ipairs(list) do if a.key == f.action then return a end end
        f.action = list[1].key
        return list[1]
    end
    -- What the fields ask for, as Points reads it.
    local function spec()
        local a, who = current(), {}
        for _, p in ipairs(f.people) do if f.chosen[p.key] then who[#who + 1] = p end end
        local v = f.reason:GetValue()
        return { who = who, acct = a.acct, take = a.take, amount = f.amount:GetText(),
            reason = v ~= OTHER and v or nil, note = v == OTHER and f.note:GetText() or nil }, a
    end

    -- The figures of whoever is chosen, the sentence and the button: again at each key typed.
    function f:Preview()
        if not self:IsShown() then return end
        local s, a = spec()
        local plan, why = P:InCore(self.scope, P.PlanMany, P, s)
        local by, moving, held = {}, 0, 0
        for _, p in ipairs(plan or {}) do
            by[p.key] = p
            if p.moved > 0 then moving = moving + 1 end
            if p.why then held = held + 1 end
        end
        for i, p in ipairs(self.people) do
            local row, x = self.rows[i], by[p.key]
            if row then
                row.box.checkbox:SetChecked(self.chosen[p.key] and true or false)
                row:Wash()
                row.after:SetText(x and ((x.why and (HELD[x.why] .. "  ") or "") .. x.after) or "")
                local ink = x and x.why and C.warn or C.text
                row.after:SetTextColor(ink.r, ink.g, ink.b)
            end
        end
        self.count:SetText(string.format(L["%d of %d chosen"], #s.who, #self.people))
        local ready = moving > 0
        local amount = math.floor(tonumber(s.amount) or 0)
        local sign = a.take and "-" or "+"
        self.go.label:SetText(ready and string.format("%s: %d \195\151 %d", a.text, moving, amount) or a.text)
        fitWidth(self.go)
        if self.go:GetWidth() < 120 then self.go:SetWidth(120) end
        if ready then self.go:Enable() else self.go:Disable() end
        self.foot:Lay(self.go)
        if ready then self.done = nil end
        local text, ink = self.done, C.ok   -- just applied: said until the next change is ready
        if not text then
            ink = C.textSoft
            if why == "who" then text = L["Choose who, in the list."]
            elseif why == "amount" then text = L["Type how many points each."]
            elseif why == "note" then text = L["Type the reason: the history keeps it."]
            elseif plan and not ready then text, ink = L["Nothing would change for them."], C.warn
            elseif plan then
                text = string.format(L["%s%d %s for %d player(s)."], sign, amount, a.unit, moving)
                if held > 0 then text = text .. " " .. string.format(L["%d held by a limit."], held) end
            end
        end
        self.say:SetText(text or "")
        self.say:SetTextColor(ink.r, ink.g, ink.b)
        self.say:ClearAllPoints()
        self.say:SetPoint("LEFT", self.foot, "LEFT", Kit.PAD - 3, -1)
        self.say:SetPoint("RIGHT", self.go, "LEFT", -12, 0)
    end

    -- Everything: the pool, the actions, the reasons and the raid's list.
    function f:Draw()
        if not self:IsShown() then return end
        local list, epgp = actions()
        local a = current()
        local owner = P:PoolOf(self.scope)
        self:SetTitle(L["Points from the raid"], ((owner == nil or owner == "") and L["Guild pool"]
            or string.format(L["%s pool"], owner)) .. " \194\183 " .. (epgp and "EPGP" or "DKP"))
        local shown = {}
        for i, b in ipairs(self.actionBtns) do
            b.action = list[i]
            b:SetShown(list[i] ~= nil)
            if list[i] then
                b.label:SetText(list[i].text)
                fitWidth(b)
                UI:SetSelected(b, list[i] == a)
                shown[#shown + 1] = b
            end
        end
        local y = UI:FlowBar(self.actionBar, shown, { gap = 6, rowGap = 4, rowH = HIT }) + 28

        local opts, keep = {}, false
        for _, r in ipairs(P:InCore(self.scope, P.GetReasons, P)) do opts[#opts + 1] = { value = r.key, text = r.name } end
        opts[#opts + 1] = { value = OTHER, text = L["Other (type it)"] }
        for _, o in ipairs(opts) do keep = keep or o.value == self.reason:GetValue() end
        self.reason:SetOptions(opts)
        self.reason:SetValue(keep and self.reason:GetValue() or OTHER)
        self.reason:SetPoint("TOPLEFT", 0, -y)
        self.amount:SetPoint("TOPLEFT", 208, -y)
        self.note:SetPoint("TOPLEFT", 322, -y)
        local typed = self.reason:GetValue() == OTHER
        self.note:SetShown(typed)
        self.noteHint:SetShown(typed)
        y = y + UI.SP.FIELD + 12

        local people, sawStart = P:RaidPlayers()
        self.people = people
        local here = {}
        for _, p in ipairs(people) do here[p.key] = true end
        for key in pairs(self.chosen) do if not here[key] then self.chosen[key] = nil end end
        self.pickBar:SetPoint("TOPLEFT", 0, -y)
        self.startBtn:SetShown(sawStart)   -- only where this client saw the raid start
        local picks = { self.allBtn }
        if sawStart then picks[2] = self.startBtn end
        picks[#picks + 1] = self.noneBtn
        for _, b in ipairs(picks) do if #people > 0 then b:Enable() else b:Disable() end end
        y = y + UI:FlowBar(self.pickBar, picks, { gap = 6, rowGap = 4, rowH = HIT }) + 6
        self.count:SetPoint("TOPLEFT", 0, -y)
        y = y + 18
        self.head:SetPoint("TOPLEFT", 0, -y)
        self.head:SetPoint("TOPRIGHT", -(tonumber(UI.SCROLL_GUTTER) or 12), -y)
        self.scroll:SetPoint("TOPLEFT", self.head, "BOTTOMLEFT", 0, 0)
        self.scroll:SetPoint("BOTTOMRIGHT", 0, 0)
        local unit = a.acct and a.unit or L["Points"]
        self.heads.name:SetText(L["Player"])
        self.heads.now:SetText(string.format(L["%s now"], unit))
        self.heads.after:SetText(string.format(L["%s after"], unit))

        local read = (a.acct == "ep" and P.EP) or (a.acct == "gp" and P.GP) or P.Get
        for i, p in ipairs(people) do
            local row = rowAt(self, i)
            row.key = p.key
            row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
            row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
            row.name:SetText(p.name .. (p.left and (" \194\183 " .. L["left the raid"]) or ""))
            local class = RAID_CLASS_COLORS and RAID_CLASS_COLORS[p.class or ""]
            local ink = (p.left and C.textSoft) or (class and GuildOS.LootMaster.OnDark(class, true)) or C.text
            row.name:SetTextColor(ink.r, ink.g, ink.b)
            row.now:SetText(tostring(P:InCore(self.scope, read, P, p.key) or 0))
            row:Show()
        end
        for i = #people + 1, #self.rows do self.rows[i]:Hide() end
        self.child:SetHeight(math.max(1, #people * ROW_H))
        self.empty:SetShown(#people == 0)
        self.empty:SetText(L["You are not in a raid: its players are listed here once you are."])
        self:Preview()
    end

    f.go:SetScript("OnClick", function()
        -- The core went away, or took another name, with the window open: nothing is given on another's pool.
        if GuildOS:ScopeNow(f.scope) ~= f.scope then f:Hide() return end
        local s, a = spec()
        local n = P:InCore(f.scope, P.AdjustMany, P, s)
        if not n then f:Preview() return end
        -- The amount goes with the click that used it, so a second click gives nothing twice.
        f.done = string.format(L["Done: %s%d %s for %d player(s)."], a.take and "-" or "+",
            math.floor(tonumber(s.amount) or 0), a.unit, n)
        f.amount:SetText("")
        f:Draw()
    end)
    -- Somebody joined or left: where that moves the rows, their clicks wait a moment.
    local function order()
        local keys = {}
        for i, p in ipairs(f.people) do keys[i] = p.key end
        return table.concat(keys, "|")
    end
    f:SetScript("OnEvent", function()
        local was = order()
        f:Draw()
        if order() ~= was then f.settledAt = GetTime() + SETTLE end
    end)
    f:HookScript("OnShow", function() f:RegisterEvent("GROUP_ROSTER_UPDATE") end)
    f:HookScript("OnHide", function()
        f:UnregisterEvent("GROUP_ROSTER_UPDATE")
        f.amount:ClearFocus()
        f.note:ClearFocus()
    end)
    return f
end

-- The window, on the points of the core `scope` ("" the guild's). Officers only, as the Accounts' own row.
function GuildOS:ShowRaidPoints(scope)
    if not self:IsOfficer() or not self.Points then return nil end
    win = win or build()
    win.scope, win.chosen, win.done = scope or "", {}, nil
    win.amount:SetText("")
    win.note:SetText("")
    win:Show()
    win:Draw()
    return win
end
