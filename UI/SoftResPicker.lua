----------------------------------------------------------------------
-- Guild OS — Soft reserve picker and the host's window (issue #544, specs/softres-game)
--
-- The picker: the open raid's loot by boss, a search that filters as you type, a Reserve / Remove button on each
-- item and "x/N" in the head. The host's popup: which raid, how many a player, for how long. Both are popups like
-- the import's (UI/FeaturePanels.lua); the logic is Modules/SoftResGame.lua's.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
if GuildOS.Client.isRetail then return end
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end

local L = GuildOS.L
local C = GuildOS.Colors
local UI = GuildOS.UI

local ROW_H, HEAD_H = 26, 24
local W, H = 520, 520

local function game() return GuildOS.SoftResGame end

-- A popup frame in the kit's look, movable, closed by Escape.
local function popup(name, w, h)
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    f:SetSize(w, h)
    f:SetPoint("CENTER")
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = UI:Edge(f) })
    f:SetBackdropColor(0.058, 0.058, 0.075, 0.98)
    f:SetBackdropBorderColor(C.border.r, C.border.g, C.border.b, C.border.a)
    UI:StylePopup(f)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    if UISpecialFrames then table.insert(UISpecialFrames, name) end
    local title = UI:CreateTitle(f, "")
    title:SetWidth(w - 60)
    title:SetWordWrap(false)
    local headerH = (rawget(GuildOS, "Kit") and GuildOS.Kit.HEADER_H) or 32
    local hint = f:CreateFontString(nil, "OVERLAY")
    GuildOS:ApplyFont(hint, UI.SP.META)
    hint:SetPoint("TOPLEFT", 12, -(headerH + 8))
    hint:SetWidth(w - 24)
    hint:SetJustifyH("LEFT")
    hint:SetWordWrap(true)
    hint:SetTextColor(C.silver.r, C.silver.g, C.silver.b)
    local close = UI:CreateCloseButton(f)
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() f:Hide() end)
    f.title, f.hint = title, hint
    return f
end

----------------------------------------------------------------------
-- The picker
----------------------------------------------------------------------
local picker

local function buildPicker()
    local f = popup("GuildOSSoftResPicker", W, H)
    local search = UI:CreateInput(f, W - 24, UI.SP.FIELD, { placeholder = L["Search items"] })
    search:SetPoint("TOPLEFT", f.hint, "BOTTOMLEFT", 0, -8)
    f.search = search

    local scroll, content = UI:CreateScrollFrame(f, "GuildOSSoftResPickerScroll")
    scroll:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -8)
    scroll:SetPoint("BOTTOMRIGHT", -30, 44)
    UI:BindScrollChildWidth(scroll, content)
    f.content = content

    local empty = UI:CreateText(f, "", 12, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    empty:SetPoint("TOP", scroll, "TOP", 0, -24)
    empty:SetWidth(W - 80)
    empty:SetJustifyH("CENTER")
    empty:SetWordWrap(true)
    f.empty = empty

    local status = UI:CreateText(f, "", 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    status:SetPoint("BOTTOMLEFT", 12, 16)
    status:SetPoint("RIGHT", f, "RIGHT", -110, 0)
    status:SetJustifyH("LEFT")
    f.status = status

    local done = UI:CreateButton(f, L["Done"], 90, 26)
    done:SetPoint("BOTTOMRIGHT", -12, 10)
    done:SetScript("OnClick", function() f:Hide() end)

    f.rows, f.heads = {}, {}
    search:HookScript("OnTextChanged", function() if f:IsShown() then GuildOS.softResPickerRefresh() end end)
    f:SetScript("OnHide", function() search:ClearFocus() end)
    return f
end

local function headRow(f, i)
    local h = f.heads[i]
    if not h then
        h = CreateFrame("Frame", nil, f.content)
        h:SetHeight(HEAD_H)
        h.text = UI:CreateHeaderText(h, "", 11)
        h.text:SetPoint("BOTTOMLEFT", 4, 4)
        local rule = h:CreateTexture(nil, "BACKGROUND")
        rule:SetTexture("Interface\\Buttons\\WHITE8x8")
        rule:SetHeight(1)
        rule:SetPoint("BOTTOMLEFT"); rule:SetPoint("BOTTOMRIGHT")
        rule:SetVertexColor(C.line.r, C.line.g, C.line.b, 1)
        f.heads[i] = h
    end
    return h
end

local function itemRow(f, i)
    local r = f.rows[i]
    if not r then
        r = CreateFrame("Frame", nil, f.content)
        r:SetHeight(ROW_H)
        r.mark = r:CreateTexture(nil, "BACKGROUND")
        r.mark:SetTexture("Interface\\Buttons\\WHITE8x8")
        r.mark:SetAllPoints()
        r.mark:SetVertexColor(C.gold.r, C.gold.g, C.gold.b, 0.12)
        r.name = UI:CreateText(r, "", 12)
        GuildOS:ApplyFont(r.name, 12, "button")
        r.name:SetPoint("LEFT", 8, 0)
        r.name:SetJustifyH("LEFT")
        if r.name.SetWordWrap then r.name:SetWordWrap(false) end
        r.others = UI:CreateText(r, "", 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
        r.btn = UI:CreateButton(r, L["Reserve"], 84, 20)
        r.btn:SetPoint("RIGHT", -4, 0)
        -- What it would do to my GuildOS Score (issue #756), in a column of its own beside the button.
        if GuildOS.GearScore then
            r.score = UI:CreateText(r, "", 12)
            GuildOS:ApplyFont(r.score, 12, "button")
            r.score:SetPoint("RIGHT", r.btn, "LEFT", -8, 0)
            r.score:SetWidth(44)
            r.score:SetJustifyH("RIGHT")
        end
        r.others:SetPoint("RIGHT", r.score or r.btn, "LEFT", -8, 0)
        r.name:SetPoint("RIGHT", r.others, "LEFT", -8, 0)
        r.btn:SetScript("OnClick", function(self)
            local ok, why = game():Toggle(self.itemId)
            if not ok and why then GuildOS:Print(why) end
            GuildOS.softResPickerRefresh()
        end)
        UI:HoverItem(r, function(row) return row.itemId end)
        f.rows[i] = r
    end
    return r
end

local function refreshPicker()
    local f = picker
    local G = game()
    if not (f and f:IsShown() and G) then return end
    local b = G:Book()
    local raid = b and G:Raid(b.raid)
    if not raid then f:Hide(); return end
    local open = G:IsOpen()
    local me = GuildOS.Compat.PlayerName() or ""
    local mine, room = {}, G:RoomFor(me)
    local picks = G:PicksOf(me)
    for _, id in ipairs(picks) do mine[id] = true end
    f.title:SetText(string.format(L["Soft reserves · %s"], raid.name))
    local endsAt = tonumber(b.endsAt) or 0
    local left = endsAt > 0 and math.max(0, math.ceil((endsAt - GetServerTime()) / 60)) or nil
    if not open then
        f.hint:SetText(L["Reserves are closed. Your picks stay for tonight's rolls."])
    elseif left then
        f.hint:SetText(string.format(L["Pick up to %d items. Closes in %d min."], room, left))
    else
        f.hint:SetText(string.format(L["Pick up to %d items. The loot master closes the window."], room))
    end
    f.status:SetText(string.format(L["Your reserves: %d/%d"], #picks, room))
    -- At the limit the count reads in gold, with the words that say so beside the disabled buttons' reason.
    local ink = #picks >= room and room > 0 and C.gold or C.textSoft
    f.status:SetTextColor(ink.r, ink.g, ink.b)

    local want = strlower(f.search:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local SR = GuildOS.SoftRes
    local y, nh, nr = 0, 0, 0
    for _, boss in ipairs(raid.bosses or {}) do
        local shown = {}
        for _, id in ipairs(boss.items or {}) do
            local name = G:ItemInfo(id)
            if want == "" or strlower(name):find(want, 1, true) then shown[#shown + 1] = id end
        end
        if #shown > 0 then
            nh = nh + 1
            local h = headRow(f, nh)
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", 0, -y); h:SetPoint("TOPRIGHT", 0, -y)
            h.text:SetText(boss.name == "Trash" and L["Trash"] or boss.name)
            -- What the numbers under it are, named over each boss (issue #756).
            if not h.score then
                h.score = UI:CreateText(h, "", 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
                h.score:SetPoint("BOTTOMRIGHT", -96, 4)
            end
            h.score:SetText(GuildOS.GearScore and GuildOS.GearScore:Mine() and L["GuildOS Score"] or "")
            h:Show()
            y = y + HEAD_H
            for _, id in ipairs(shown) do
                nr = nr + 1
                local r = itemRow(f, nr)
                r.itemId = id
                r.btn.itemId = id
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", 0, -y); r:SetPoint("TOPRIGHT", 0, -y)
                local name, quality = G:ItemInfo(id)
                r.name:SetText(name)
                UI:SetInk(r.name, GuildOS.QualityColors[quality or 1] or C.text)
                -- How many others reserved it, only where the sheet is everybody's to read (the site may hide it, R8).
                local count = 0
                if SR and SR:OthersVisible() then
                    for _, e in ipairs(SR:GetReserves(id)) do
                        if not G.SameRaider(e.name, me) then count = count + 1 end
                    end
                end
                r.others:SetText(count > 1 and string.format(L["%d others"], count) or count == 1 and L["1 other"] or "")
                if r.score then
                    local gain, gainInk = GuildOS.ScoreTip.GainShort(GuildOS.GearScore:MyGain(id))
                    r.score:SetText(gain or "")
                    if gainInk then UI:SetInk(r.score, gainInk) end
                end
                local had = mine[id] == true
                r.mark:SetShown(had)
                r.btn.label:SetText(had and L["Remove"] or L["Reserve"])
                local full = not had and #picks >= room
                if open and not full then r.btn:Enable() else r.btn:Disable() end
                UI:SetDisabledReason(r.btn, not open and L["Reserves are closed."] or full and L["You are at your soft reserve limit."] or nil)
                r:Show()
                y = y + ROW_H
            end
        end
    end
    for i = nh + 1, #f.heads do f.heads[i]:Hide() end
    for i = nr + 1, #f.rows do f.rows[i]:Hide() end
    f.content:SetHeight(math.max(1, y))
    f.empty:SetShown(nr == 0)
    f.empty:SetText(want ~= "" and string.format(L["No item of %s matches \"%s\". Try part of the name."], raid.name, want) or L["This raid has no items listed yet."])
end
GuildOS.softResPickerRefresh = function() refreshPicker() end

function GuildOS:ShowSoftResPicker()
    local G = game()
    local b = G and G:Book()
    if not (b and G:InForce()) then
        GuildOS:Print(L["No soft reserve window is open in your raid."])
        return
    end
    picker = picker or buildPicker()
    picker:Show()
    refreshPicker()
end

----------------------------------------------------------------------
-- The host's popup: raid, reserves a player, how long
----------------------------------------------------------------------
local host

local function buildHost()
    local f = popup("GuildOSSoftResHost", 400, 250)
    f.title:SetText(L["Open soft reserves"])
    f.hint:SetText(L["Raiders pick from the raid's loot list. Reopening the same raid tonight keeps their picks."])
    local G = game()

    local function label(text, anchor, dy)
        local fs = UI:CreateText(f, text, 12)
        fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, dy)
        return fs
    end
    local raidLabel = label(L["Raid"], f.hint, -14)
    local raidDD = UI:CreateDropdown(f, 230, UI.SP.FIELD)
    local opts = {}
    for _, r in ipairs(G:Raids()) do opts[#opts + 1] = { value = r.key, text = r.name } end
    raidDD:SetOptions(opts)
    f.raidDD = raidDD

    local maxLabel = label(L["Reserves a player"], raidLabel, -20)
    local maxDD = UI:CreateDropdown(f, 80, UI.SP.FIELD)
    local mopts = {}
    for i = 1, G.MAX_PICKS do mopts[i] = { value = i, text = tostring(i) } end
    maxDD:SetOptions(mopts)
    maxDD:SetValue(G.DEFAULT_PICKS)
    f.maxDD = maxDD

    local timeLabel = label(L["Open for"], maxLabel, -20)
    local timeDD = UI:CreateDropdown(f, 160, UI.SP.FIELD)
    -- The fields start past the widest label (de "Reservierungen pro Spieler"), and the popup grows to hold them.
    local labelW = 0
    for _, fs in ipairs({ raidLabel, maxLabel, timeLabel }) do labelW = math.max(labelW, math.ceil(fs:GetStringWidth() or 0)) end
    local x = math.max(100, labelW + 12)
    raidDD:SetPoint("LEFT", raidLabel, "LEFT", x, 0)
    maxDD:SetPoint("LEFT", maxLabel, "LEFT", x, 0)
    timeDD:SetPoint("LEFT", timeLabel, "LEFT", x, 0)
    local width = math.max(400, 12 + x + 230 + 24)
    f:SetWidth(width)
    f.title:SetWidth(width - 60)
    f.hint:SetWidth(width - 24)
    local topts = {}
    for _, m in ipairs(G.DURATIONS) do
        topts[#topts + 1] = { value = m, text = m > 0 and string.format(L["%d min"], m) or L["Until I close it"] }
    end
    timeDD:SetOptions(topts)
    timeDD:SetValue(G.DEFAULT_MINUTES)
    f.timeDD = timeDD

    local openBtn = UI:CreateButton(f, L["Open and announce"], 150, 26)
    openBtn:SetPoint("BOTTOMRIGHT", -12, 10)
    UI:SetButtonVariant(openBtn, "primary")
    openBtn:SetScript("OnClick", function()
        local ok, why = G:Open(raidDD:GetValue(), maxDD:GetValue(), timeDD:GetValue())
        if not ok then GuildOS:Print(why); return end
        f:Hide()
    end)
    local cancel = UI:CreateButton(f, L["Cancel"], 80, 26)
    cancel:SetPoint("RIGHT", openBtn, "LEFT", -6, 0)
    cancel:SetScript("OnClick", function() f:Hide() end)
    return f
end

function GuildOS:ShowSoftResHost()
    local G = game()
    if not (G and G:CanHost()) then
        GuildOS:Print(L["Only the raid leader or the master looter can open soft reserves."])
        return
    end
    host = host or buildHost()
    local b = G:Book()
    host.raidDD:SetValue(G:CurrentRaidKey() or (b and G:InForce() and b.raid) or (G:Raids()[1] or {}).key)
    if b and G:InForce() and b.max then host.maxDD:SetValue(b.max) end
    host:Show()
end

-- A raider's client hears a window open: say so, with the way to the picker.
function GuildOS.SoftResGame:OnOpened()
    local b = self:Book()
    local raid = b and self:Raid(b.raid)
    if not raid then return end
    GuildOS:Print(string.format(L["Soft reserves are open for %s: type /gos sr to pick up to %d items."], raid.name, self:RoomFor(GuildOS.Compat.PlayerName() or "")))
    if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then PlaySound(SOUNDKIT.RAID_WARNING) end
    if not InCombatLockdown or not InCombatLockdown() then GuildOS:ShowSoftResPicker() end
end
