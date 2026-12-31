----------------------------------------------------------------------
-- Guild OS - Settings (issue #367)
-- Six sub-tabs, as the other hubs have them. Each page is built once and laid
-- out again on a resize; nothing is created when a sub-tab is switched or the
-- window changes size. Members read the guild's rules; officers change them.
-- A change that needs a reload lights one strip at the bottom of the panel.
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local UI = GuildOS.UI
-- Drawn on a parchment card in the Officers' Room and Settings (specs/salao/fase3.md): the text takes the
-- paper's inks and a class its colour on the paper (UI/Kit.lua); a floating window, the wood's (WOOD).
local Kit = rawget(GuildOS, "Kit")
local C = Kit and Kit.PAPER or GuildOS.Colors
local WOOD = GuildOS.Colors
local function rule(row) if Kit then Kit:Rule(row) end end
local function checkbox(parent, text, size)
    if Kit then return Kit:Checkbox(parent, text, size) end
    return GuildOS.UI:CreateCheckbox(parent, text, size)
end
local L = GuildOS.L
local MEDIA = GuildOS.MEDIA or "Interface\\AddOns\\GuildOS\\Media\\"   -- Core/Config.lua (a harness may load this without it)
local WHITE8 = "Interface\\Buttons\\WHITE8x8"

local SUBS = {
    { key = "profile",   label = L["Profile"] },
    { key = "interface", label = L["Interface"] },
    { key = "chat",      label = L["Chat and alerts"] },
    -- Every popup switch on one page (#612).
    { key = "notifications", label = L["Notifications"] },
    { key = "modules",   label = L["Modules"] },
    { key = "rules",     label = L["Guild rules"] },
    { key = "data",      label = L["Data and support"] },
    -- Live usage, the biggest spikes and a report to copy (#753): UI/PerfPanel.lua builds it on this page's form.
    { key = "performance", label = L["Performance"] },
    { key = "credits",   label = L["Credits"] },
    -- The help hub (specs/salao/onboarding.md): UI/HelpPanel.lua builds it on this page's form.
    { key = "help",      label = L["Help"] },
}
-- The categories before #367, so an old deep link or command still lands on the right page.
local OLD_KEYS = { general = "profile", raid = "rules", officer = "rules", about = "data" }

local TWO_CARDS_W = 900   -- a page lays its cards in two columns from here (#449), one below
local GRID_TWO_W  = 560   -- a card's own grid (the module lists) splits in two from this inner width
local ROW_GAP     = 8
local SUB_INDENT  = 22    -- a sub-option sits under its parent's label
local NOTE_INDENT = 22    -- a checkbox's explanation starts where its label does
local LABEL_W     = 260   -- a field's label column, so the boxes line up; narrower on a narrow page
local TAB_H, TAB_MIN, TAB_PAD = 28, 60, 20
local STRIP_H     = 34
local CARD_PAD, CARD_TOP, CARD_GAP = 14, 36, 12   -- a section's card: its padding, its title's band, between two

-- Tabs have no description of their own in the registry; the Modules page says what each holds.
local TAB_DESC = {
    raids        = L["Sessions, raiders, cores and audit"],
    loot         = L["The loot rule, accounts, lists and history"],
    dkp          = L["Points accounts, in Loot"],
    wishlist     = L["The guild's wishlists, in Loot"],
    recipes      = L["Who in the guild crafts what"],
    guild        = L["Calendar, activity, bulletin and polls"],
    groups       = L["Groups being formed and who is looking"],
    journal      = L["The guild's journal"],
    achievements = L["What the guild has earned"],
    alliance     = L["The shared /g and the alliance room with allied guilds"],
    recruitment  = L["Recruiting, the scanner and auto-invite"],
    trials       = L["Trial members and their progress"],
    management   = L["Ranks, inactivity, bans and the audit log"],
    web          = L["Publishing to guildos.me"],
}

----------------------------------------------------------------------
-- What waits for a reload. A setting switched back to how it loaded is no
-- longer waiting, so the strip counts real changes only.
----------------------------------------------------------------------
local boot            -- the font and module states at the first build
local pending = {}
local strip           -- the panel's reload strip, once built

local function updateStrip()
    if not strip then return end
    local n = 0
    for _ in pairs(pending) do n = n + 1 end
    strip.text:SetText(n == 1 and L["1 change applies after you reload the interface."]
        or string.format(L["%d changes apply after you reload the interface."], n))
    strip:SetShown(n > 0)
    if strip.onToggle then strip.onToggle(n > 0) end
end

local function markReload(key, waiting)
    pending[key] = waiting and true or nil
    updateStrip()
end

----------------------------------------------------------------------
-- A page: rows top to bottom, re-anchored by Layout. A row is an object and
-- how to size it: a fixed height, a measured FontString, or a place function
-- that arranges what it holds for the width and returns its height.
----------------------------------------------------------------------
local Form = {}
Form.__index = Form

local function newForm(content)
    return setmetatable({ content = content, rows = {}, syncs = {} }, Form)
end

local function num(v, fallback)
    return type(v) == "number" and v or fallback
end

-- The label column on a page `w` wide: LABEL_W, or 40% of a narrow page, so the control still fits.
local function labelColumn(w, want)
    return math.min(want or LABEL_W, math.floor(w * 0.4))
end

local function textHeight(fs)
    local h = num(fs.GetStringHeight and fs:GetStringHeight(), 0)
    return h > 0 and math.ceil(h) or 14
end

function Form:Row(obj, opts)
    opts = opts or {}
    self.rows[#self.rows + 1] = { obj = obj, gap = opts.gap or ROW_GAP, indent = opts.indent or 0,
        h = opts.h, wide = opts.wide, shown = opts.shown, place = opts.place, card = opts.card, span = opts.span }
    return obj
end

-- `fn` re-reads one control's value; Refresh runs them all, then lays the page out again.
function Form:Sync(fn)
    self.syncs[#self.syncs + 1] = fn
end

function Form:Refresh()
    for _, fn in ipairs(self.syncs) do GuildOS:SafeCall(fn) end
    return self:Layout()
end

-- The page (#449, the mockup's config screens): what comes before the first section sits on the wood across
-- the page; each section is a parchment card, its rows laid inside the card's own width (CARD_PAD in, under
-- its title) and anchored to the card, so a row never runs past it. From TWO_CARDS_W the cards go in two
-- columns, each to the shorter one (masonry, in order); a card made with `span` (a module grid) takes the
-- whole width under both. Below TWO_CARDS_W one column, the cards as wide as the page. Records each card's
-- place and each row's box in self.placed, for the tests.
function Form:Layout(width)
    width = num(width, 0)
    if width < 1 then width = num(UI.LaidWidth and UI:LaidWidth(self.content), 0) end
    if width < 1 then width = self.width or 640 end
    self.width = width
    local two = width >= TWO_CARDS_W
    local colW = two and math.floor((width - CARD_GAP) / 2) or width
    self.placed = {}

    -- Blocks: the rows on the wood before any section, then a section with its rows.
    local pre, blocks, cur = {}, {}, nil
    for _, r in ipairs(self.rows) do
        if r.card then cur = { card = r, rows = {} }; blocks[#blocks + 1] = cur
        elseif cur then cur.rows[#cur.rows + 1] = r
        else pre[#pre + 1] = r end
    end

    local y, first = 0, true
    for _, r in ipairs(pre) do
        local on = not r.shown or r.shown() and true or false
        r.obj:SetShown(on)
        if on then
            if not first then y = y + r.gap end
            first = false
            r.obj:ClearAllPoints()
            r.obj:SetPoint("TOPLEFT", self.content, "TOPLEFT", r.indent, -y)
            if r.wide then r.obj:SetWidth(math.max(1, width - r.indent)) end
            y = y + (r.place and r.place(r.obj, width - r.indent, width - r.indent) or r.h or textHeight(r.obj))
        end
    end
    if y > 0 then y = y + CARD_GAP end

    local colY = { y, y }
    for _, b in ipairs(blocks) do
        local card = b.card.obj
        local on = not b.card.shown or b.card.shown() and true or false
        card:SetShown(on)
        if not on then
            for _, r in ipairs(b.rows) do r.obj:SetShown(false) end
        else
            local span = b.card.span or not two
            local cw = span and width or colW
            local inner = cw - 2 * CARD_PAD
            card:SetWidth(math.max(1, cw))
            local yy, firstRow = CARD_TOP, true
            for _, r in ipairs(b.rows) do
                local ron = not r.shown or r.shown() and true or false
                r.obj:SetShown(ron)
                if ron then
                    if not firstRow then yy = yy + r.gap end
                    firstRow = false
                    local w = inner - r.indent
                    r.obj:ClearAllPoints()
                    r.obj:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD + r.indent, -yy)
                    if r.wide then r.obj:SetWidth(math.max(1, w)) end
                    local h = r.place and r.place(r.obj, w, w) or r.h or textHeight(r.obj)
                    self.placed[#self.placed + 1] = { card = card, row = r.obj, x = CARD_PAD + r.indent, w = w, cardW = cw }
                    yy = yy + h
                end
            end
            local ch = yy + CARD_PAD
            card:SetHeight(math.max(1, ch))
            card:ClearAllPoints()
            local x, top
            if span then
                top = math.max(colY[1], colY[2])
                x = 0
                colY[1], colY[2] = top + ch + CARD_GAP, top + ch + CARD_GAP
            else
                local c = (colY[2] < colY[1]) and 2 or 1
                top, x = colY[c], (c - 1) * (colW + CARD_GAP)
                colY[c] = top + ch + CARD_GAP
            end
            card:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -top)
        end
    end
    local h = math.max(colY[1], colY[2])
    if #blocks > 0 then h = h - CARD_GAP end
    self.content:SetHeight(math.max(1, h))
    return h
end

-- A section: a parchment card titled `title` (Cinzel, the paper's dark red, never upper case), behind the rows
-- that follow it up to the next section. Under the page's other parts, so their text draws over it.
-- opts.span: the card takes the page's whole width (a grid of its own), under both columns.
function Form:Section(title, shown, opts)
    local card = UI:CreateCard(self.content, title)
    card:SetFrameLevel(math.max(0, (self.content:GetFrameLevel() or 1) - 1))
    card:SetHeight(CARD_TOP)
    self.hasCard = true
    return self:Row(card, { card = true, shown = shown, span = opts and opts.span })
end

-- A paragraph in Sans 11, textSoft, wrapped to the page.
-- opts.ink: another colour (C.danger for a refusal said in words).
function Form:Note(text, opts)
    opts = opts or {}
    -- Before the page's first card it is on the wood: the wood's soft ink there.
    local ink = opts.ink or (self.hasCard and C.textSoft or WOOD.textSoft)
    local fs = UI:CreateText(self.content, text, 11, ink.r, ink.g, ink.b)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(true)
    return self:Row(fs, { gap = opts.gap or 2, indent = opts.indent, wide = true, shown = opts.shown })
end

-- A checkbox, its explanation under the label. `set` gets true or false; the page re-syncs after it,
-- so a sub-option greys out with its parent. opts: indent, enabled (a function), shown, disabledReason (a string,
-- shown in a tooltip while the box is greyed out).
function Form:Check(label, desc, get, set, opts)
    opts = opts or {}
    local indent = opts.indent or 0
    local f = checkbox(self.content, label, 18)
    if f.label then   -- the label ends at the page's edge rather than running past it
        f.label:SetPoint("RIGHT", f, "RIGHT", 0, 0)
        f.label:SetJustifyH("LEFT")
        f.label:SetWordWrap(false)
    end
    local cb = f.checkbox
    cb.onChanged = function(_, checked)
        set(checked and true or false)
        self:Refresh()
    end
    if opts.disabledReason and cb.HookScript then
        cb:HookScript("OnEnter", function(box)
            if box.IsEnabled and not box:IsEnabled() and GameTooltip then
                GameTooltip:SetOwner(box, "ANCHOR_RIGHT")
                GameTooltip:SetText(opts.disabledReason, 1, 0.82, 0.5, 1, true)
                GameTooltip:Show()
            end
        end)
        cb:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    self:Sync(function()
        cb:SetChecked(get() and true or false)
        if opts.enabled then
            if opts.enabled() then cb:Enable() else cb:Disable() end
        end
    end)
    self:Row(f, { gap = opts.gap, indent = indent, h = 18, wide = true, shown = opts.shown })
    if desc then self:Note(desc, { indent = indent + NOTE_INDENT, shown = opts.shown }) end
    return f
end

-- Buttons side by side, wrapping when the page is narrow. Each spec is { label, onClick, w = width,
-- variant = "danger" }. Returns the buttons.
function Form:Buttons(list, opts)
    opts = opts or {}
    local holder = CreateFrame("Frame", nil, self.content)
    holder:SetSize(1, 26)
    local btns = {}
    for _, spec in ipairs(list) do
        local b = UI:CreateButton(holder, spec[1], spec.w or 150, 26)
        if spec.variant then UI:SetButtonVariant(b, spec.variant) end
        b:SetScript("OnClick", spec[2])
        btns[#btns + 1] = b
    end
    holder.buttons = btns
    self:Row(holder, { gap = opts.gap, indent = opts.indent, wide = true, shown = opts.shown,
        place = function(_, w)
            local x, y = 0, 0
            for _, b in ipairs(btns) do
                local bw = num(b:GetWidth(), 150)
                if x > 0 and x + bw > w then x, y = 0, y + 32 end
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", holder, "TOPLEFT", x, -y)
                x = x + bw + 8
            end
            holder:SetHeight(y + 26)
            return y + 26
        end })
    return btns
end

-- One test or tool: its button, and what it does beside it on one line.
function Form:Action(label, desc, onClick)
    local holder = CreateFrame("Frame", nil, self.content)
    holder:SetSize(1, 26)
    local b = UI:CreateButton(holder, label, 200, 26)
    b:SetPoint("LEFT", 0, 0)
    b:SetScript("OnClick", onClick)
    local d = UI:CreateText(holder, desc, 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    d:SetPoint("LEFT", b, "RIGHT", 10, 0)
    d:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
    d:SetJustifyH("LEFT")
    d:SetWordWrap(false)
    self:Row(holder, { h = 26, wide = true })
    return b
end

-- A box with a label before it and a Save button after it (UI:AttachSaveButton). The border turns gold
-- while it has the keyboard. opts: w, max, numeric, get (fills it), save(box), saveText, hint, indent.
function Form:Field(label, opts)
    local holder = CreateFrame("Frame", nil, self.content)
    holder:SetSize(1, 24)
    local lbl = UI:CreateText(holder, label, 12, C.text.r, C.text.g, C.text.b)
    lbl:SetPoint("LEFT", 0, 0)
    lbl:SetJustifyH("LEFT")
    lbl:SetWordWrap(false)
    local box = CreateFrame("EditBox", nil, holder, "BackdropTemplate")
    box:SetSize(opts.w or 160, 22)
    box:SetBackdrop({ bgFile = WHITE8, edgeFile = WHITE8, edgeSize = GuildOS.UI:Edge(box) })
    rule(box)
    -- The paper's light field and its tan line (the mockup's `.field input` on a card).
    box:SetBackdropColor(C.paperLight.r, C.paperLight.g, C.paperLight.b, 1)
    box:SetBackdropBorderColor(C.paperEdge.r, C.paperEdge.g, C.paperEdge.b, 1)
    box:SetTextInsets(6, 6, 0, 0)
    GuildOS:ApplyFont(box, 12, opts.numeric and "tableNum" or nil)
    box:SetTextColor(C.text.r, C.text.g, C.text.b)
    box:SetMaxLetters(opts.max or 64)
    if opts.numeric then box:SetNumeric(true) end
    box:SetAutoFocus(false)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEditFocusGained", function(self) self:SetBackdropBorderColor(WOOD.paperTitle.r, WOOD.paperTitle.g, WOOD.paperTitle.b, 1) end)
    box:SetScript("OnEditFocusLost", function(self) self:SetBackdropBorderColor(C.paperEdge.r, C.paperEdge.g, C.paperEdge.b, 1) end)
    UI:AttachSaveButton(box, opts.save, { text = opts.saveText, parent = holder })
    if opts.hint then
        local hint = UI:CreateText(holder, opts.hint, 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
        hint:SetPoint("LEFT", box.saveButton, "RIGHT", 8, 0)
        hint:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
        hint:SetJustifyH("LEFT")
        hint:SetWordWrap(false)
    end
    if opts.get then
        self:Sync(function()
            if not box:HasFocus() then box:SetText(tostring(opts.get() or "")) end
        end)
    end
    self:Row(holder, { wide = true, gap = opts.gap, indent = opts.indent, shown = opts.shown,
        place = function(_, w)
            local lw = labelColumn(w, opts.labelW)
            lbl:SetWidth(lw)
            box:ClearAllPoints()
            box:SetPoint("LEFT", holder, "LEFT", lw + 8, 0)
            -- The box gives way before its Save button does.
            local saveW = num(box.saveButton and box.saveButton:GetWidth(), 60)
            box:SetWidth(math.max(40, math.min(opts.w or 160, w - lw - 8 - 6 - saveW)))
            return 24
        end })
    return box
end

-- A rule a member reads: its label, then its value, on one line.
function Form:Value(label, value, opts)
    opts = opts or {}
    local holder = CreateFrame("Frame", nil, self.content)
    holder:SetSize(1, 18)
    local lbl = UI:CreateText(holder, label, 12, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    lbl:SetPoint("LEFT", 0, 0)
    lbl:SetJustifyH("LEFT")
    lbl:SetWordWrap(false)
    local v = UI:CreateText(holder, "", 12, C.text.r, C.text.g, C.text.b)
    if opts.numeric then GuildOS:ApplyFont(v, nil, "tableNum") end
    v:SetJustifyH("LEFT")
    v:SetWordWrap(false)
    self:Sync(function() v:SetText(tostring(value() or "")) end)
    self:Row(holder, { wide = true, gap = opts.gap, indent = opts.indent, shown = opts.shown,
        place = function(_, w)
            local lw = labelColumn(w)
            lbl:SetWidth(lw)
            v:ClearAllPoints()
            v:SetPoint("LEFT", holder, "LEFT", lw + 8, 0)
            v:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
            return 18
        end })
    return v
end

-- Cells in one column, or two from TWO_COL_W; with opts.colW, as many of that width as fit the page.
-- Each cell is a frame made by `make(holder, item)`.
function Form:Grid(make, list, cellH, opts)
    opts = opts or {}
    local holder = CreateFrame("Frame", nil, self.content)
    holder:SetSize(1, cellH)
    local cells = {}
    for _, item in ipairs(list) do cells[#cells + 1] = make(holder, item) end
    self:Row(holder, { gap = opts.gap, shown = opts.shown, place = function(_, w, full)
        local cols, colW
        if opts.colW then
            colW = opts.colW
            cols = math.max(1, math.floor((w + 24) / (colW + 24)))
        else
            cols = (full >= GRID_TWO_W and #cells > 1) and 2 or 1
            colW = cols == 2 and math.floor((full - 24) / 2) or w
        end
        for i, c in ipairs(cells) do
            local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", holder, "TOPLEFT", col * (colW + 24), -row * (cellH + 8))
            c:SetWidth(colW)
            if c.Relayout then c:Relayout(colW) end
        end
        local h = math.max(1, math.ceil(#cells / cols) * (cellH + 8) - 8)
        holder:SetSize(cols == 2 and full or w, h)
        return h
    end })
    return cells
end

----------------------------------------------------------------------
-- The pages
----------------------------------------------------------------------
local PAGES = {}

-- Every popup switch, one page (#612): where they wait first, then each kind, then the Call to Arms.
PAGES.notifications = function(F)
    F:Section(L["In dungeons, raids and battlegrounds"])
    F:Check(L["Hold popups until I leave"],
        L["GuildOS popups wait while you are inside and open one at a time once you are out. The raid start prompt still opens; a Call to Arms becomes a chat line."],
        function() return GuildOS:InstanceQuietOn() end,
        function(checked) GuildOS:SetInstanceQuietOn(checked) end)
    -- The recruitment popup (officers' timer and members' auto recruit), per character, on by default. Held already
    -- while the switch above is on (RecruitPopupQuietNow): shown ticked and greyed out then.
    F:Check(L["Keep recruitment quiet in dungeons, raids and battlegrounds"],
        L["No recruitment popup while you are inside an instance. It comes back once you are out."],
        function() return GuildOS:InstanceQuietOn() or GuildOS:RecruitQuietInInstances() end,
        function(checked) GuildOS:SetRecruitQuietInInstances(checked) end,
        { enabled = function() return not GuildOS:InstanceQuietOn() end,
          disabledReason = L["Already held by 'Hold popups until I leave'."] })

    -- The join, leave and alt popups (#539), each one switch for this character, on by default. The join and leave
    -- ones only ever open for officers; the alt one for everybody.
    F:Section(L["Popups"])
    F:Note(L["A popup turned off stays closed on this character, with nothing in chat. Also /gos popups."], { gap = 4 })
    local POPUP_DESC = {
        join = L["The welcome to send with a click, and the notice when a former member returns. Other officers still send the welcome."],
        leave = L["The window about the player's alts, a note and a ban. Former members still has it all."],
        alt = L["The question at login about linking your own characters. Detect my alts on your sheet still asks."],
    }
    local function officerOnly() return GuildOS:IsOfficer() end
    for _, kind in ipairs(GuildOS.POPUP_KINDS) do
        F:Check(GuildOS.PopupKindLabel(kind), POPUP_DESC[kind],
            function() return GuildOS:PopupOn(kind) end,
            function(checked) GuildOS:SetPopupOn(kind, checked) end,
            { shown = kind ~= "alt" and officerOnly or nil })
    end

    -- The Call to Arms' own switches (the same ones as on its tab, Modules/CallToArms.lua).
    local CTA = GuildOS.CallToArms
    if CTA then
        F:Section(L["Call to Arms"])
        F:Check(L["Show popups"], L["Off: a call is a chat line."],
            function() return CTA:PopupsOn() end,
            function(checked) GuildOS:SetSetting("ctaPopups", checked and true or false) end)
        F:Check(L["Quiet in instances and combat"], L["A chat line instead of the popup while you are fighting, and inside instances when Hold is off."],
            function() return CTA:QuietOn() end,
            function(checked) GuildOS:SetSetting("ctaQuiet", checked and true or false) end)
    end
end

PAGES.profile = function(F)
    F:Section(L["Your raid roles"])
    local picker = GuildOS:CreateRolePicker(F.content)
    F:Sync(function() if picker.refresh then picker.refresh() end end)   -- onboarding has a picker too
    F:Row(picker, { h = 24, gap = 10 })
    F:Note(L["Roles you're willing to play. Your guild's Raiders list picks this up automatically, so no officer has to set it."], { gap = 6 })

    F:Section(L["Notices"])
    F:Check(L["Show login digest"], L["What changed in the guild since your last login."],
        function() return not (GuildOS.db.digest and GuildOS.db.digest.enabled == false) end,
        function(checked)
            GuildOS.db.digest = GuildOS.db.digest or {}
            GuildOS.db.digest.enabled = checked
        end)
    F:Buttons({ { L["Show the digest now"], function() if GuildOS.Digest then GuildOS.Digest:Show() end end, w = 170 } },
        { indent = NOTE_INDENT })

    -- WoW: Forever's guild feed on guildos.me (issue #205), and the live guild map (#449): the member's own choice.
    if GuildOS.Journal or GuildOS.GuildMap or GuildOS.Family then F:Section(L["Privacy"]) end
    -- The guild family (site spec 127): naming this account's characters to the family is the player's to choose.
    if GuildOS.Family then
        F:Check(L["Tell the family which characters are mine"],
            L["Off unless you turn it on. Once a session your client names your characters in the family's guilds on the family's channel, where every member of every guild of the family who runs GuildOS can read it, so your characters there show as one person. Characters you said no to in the alt question are never named."],
            function() return GuildOS.Family:SharesChars() end,
            function(checked) GuildOS.Family:SetSharesChars(checked) end)
    end
    if GuildOS.Journal then
        F:Check(L["Don't name me in Discord posts"], L["The guild's Discord posts leave your name out."],
            function() return GuildOS.Journal:IsOptedOut() end,
            function(checked) GuildOS.Journal:SetOptedOut(checked) end)
    end
    if GuildOS.GuildMap then
        F:Check(L["Share my position with the guild"],
            L["Guildmates see where you are while one of them has the guild map open, and your zone when you change zones; in an instance only its name, nothing in combat there. Not allied guilds: that is the switch below."],
            function() return GuildOS.GuildMap:IsSharing() end,
            function(checked) GuildOS.GuildMap:SetSharing(checked) end)
        -- Its own consent, off by default (#449 review): other guilds' members are not the player's guild.
        F:Check(L["Share my position with allied guilds"],
            L["Off unless you turn it on. Members of the allied guilds on the alliance's channel see your zone and where you are in it, about every 15 s while you move and every 60 s when still; never in an instance. Only while the switch above is on and your leader shares the map with the alliance."],
            function() return GuildOS.GuildMap:IsSharingAllies() end,
            function(checked) GuildOS.GuildMap:SetSharingAllies(checked) end,
            { indent = SUB_INDENT, enabled = function() return GuildOS.GuildMap:IsSharing() end })
        F:Check(L["Show guildmates on my map"],
            L["Off: no guildmate on your world map or minimap, and GuildOS asks nobody for positions. Campfires stay."],
            function() return GuildOS.GuildMap:IsShowingOthers() end,
            function(checked) GuildOS.GuildMap:SetShowingOthers(checked) end)
    end
    -- The member's own birthday (issue #428): the day and the month, for the guild's calendar.
    local BD = GuildOS.Birthdays
    if BD then
        F:Section(L["Birthday"])
        local box = F:Field(L["Your birthday"], { w = 80, max = 10, hint = BD:Hint(),
            get = function() return BD:Text(BD:Mine()) or "" end,
            save = function(b) GuildOS.Birthdays:SetMineText(b:GetText()); F:Refresh() end })
        F:Check(L["Show my birthday to the guild"],
            L["Only the day and the month, never the year. Untick it to remove it from everybody's GuildOS."],
            function() return BD:Mine() ~= nil end,
            function(checked)
                if checked then GuildOS.Birthdays:SetMineText(box:GetText()) else GuildOS.Birthdays:ClearMine() end
            end)
        F:Check(L["Announce birthdays in guild chat"],
            L["Officers: one line in /g on the day for each member, however many officers are online."],
            function() return BD:AnnounceOn() end,
            function(checked) BD:SetAnnounce(checked) end,
            { shown = function() return GuildOS:IsOfficer() end })
    end

    -- The member's own declared absence (guildos-web#1400): from a day to a day, at most 60, a reason only officers
    -- read on guildos.me. While it runs nobody removes or demotes this character for inactivity. One Save for the
    -- three boxes (Enter in any of them saves too); the refusal is said under them, in words, never by a colour alone.
    local AB = GuildOS.Absences
    if AB then
        F:Section(L["Absence"])
        F:Note(L["Going to be away? While it lasts the guild does not remove or demote you for inactivity, and the days do not count against your attendance. Up to 60 days; you can renew it."], { gap = 4 })
        local function mine() return GuildOS:IsOnGuildDB() and AB:Mine() or nil end
        local function dateOf(field)
            local a = mine()
            return a and AB.DateText(a[field], AB:MonthFirst()) or ""
        end
        local status = F:Note("", { gap = 2, shown = function() return mine() ~= nil end })
        F:Sync(function()
            local a = mine()
            local text = a and string.format(L["Away from %s until %s."], AB.DateText(a.from, AB:MonthFirst()),
                AB.DateText(a.to, AB:MonthFirst())) or ""
            local state = a and AB:StateOf(a)
            if state == "waiting" then text = text .. " " .. L["It counts once an officer approves it."]
            elseif state == "refused" then text = text .. " " .. L["The officers did not approve it."] end
            status:SetText(text)
        end)
        local errText = ""
        local fromBox, toBox, reasonBox
        local WHY = {
            date = L["Type the dates like %s."], span = L["The end must be on or after the start, at most 60 days."],
            past = L["The start can be at most 7 days ago."], ahead = L["The start can be at most 60 days ahead."],
            reason = L["The reason is one line, with no vertical bar."], overlap = L["You already have an absence on those days."],
            guild = L["You are not in a guild."],
        }
        local function say(code)
            errText = code and string.format(WHY[code] or WHY.date, AB:Hint()) or ""
            F:Refresh()
        end
        local function save()
            local today = AB.IsoDay(GetServerTime())
            local from = AB.ParseDate(fromBox:GetText(), AB:MonthFirst(), today)
            local to = from and AB.ParseDate(toBox:GetText(), AB:MonthFirst(), from) or nil
            if not from or not to then return say("date") end
            local held = mine()
            local reason = strtrim(reasonBox:GetText() or "")
            local a, why = AB:Declare(from, to, reason ~= "" and reason or nil, held and held.id or nil)
            if not a then return say(why) end
            say(nil)
            GuildOS:Print(string.format(L["Away from %s until %s."], AB.DateText(a.from, AB:MonthFirst()), AB.DateText(a.to, AB:MonthFirst())))
        end
        fromBox = F:Field(L["From"], { w = 80, max = 10, hint = AB:Hint(), save = save, get = function() return dateOf("from") end })
        toBox = F:Field(L["Until"], { w = 80, max = 10, hint = AB:Hint(), save = save, get = function() return dateOf("to") end })
        -- The reason's button saves the three (one Save, never three): the dates' own buttons are hidden, Enter saves.
        reasonBox = F:Field(L["Reason (only officers read it)"], { w = 180, max = AB.REASON_MAX, save = save,
            saveText = L["Save absence"], get = function() local a = mine(); return a and a.reason or "" end })
        for _, box in ipairs({ fromBox, toBox }) do if box.saveButton then box.saveButton:Hide() end end
        if reasonBox.saveButton then reasonBox.saveButton:SetWidth(120) end
        local err = F:Note("", { gap = 2, shown = function() return errText ~= "" end })
        F:Sync(function() err:SetText(errText) end)
        F:Buttons({
            { L["I'm back"], function()
                local a = mine()
                if a and AB:EndMine(a.id) then GuildOS:Print(L["Welcome back: your absence is over."]) end
                say(nil)
            end, w = 110 },
            { L["Renew"], function()
                local a = mine()
                if not a then return end
                local n, why = AB:Renew(a.id)
                say(not n and why or nil)
            end, w = 90 },
        }, { gap = 4, shown = function() return mine() ~= nil end })
    end

    -- Ask the officers (#700, guildos-web#1646): a question, a concern or an idea, only for the officers. It waits for
    -- the companion's next upload; the site posts it in the guild's ticket channel and the answer comes by a Discord
    -- DM, never back here. The kind is a pill, the message a box of its own; the refusal is said in words.
    local TK = GuildOS.Tickets
    if TK then
        F:Section(L["Ask the officers"])
        F:Note(L["A question, a concern or an idea for your guild's officers only. It goes with the companion's next upload to guildos.me and the officers get it on Discord. Their answer comes to you as a Discord DM from the GuildOS bot, so link this character to your Discord on guildos.me first."], { gap = 4 })
        local kind, errText = "question", ""
        local KIND_TEXT = { question = L["Question"], concern = L["Concern"], idea = L["Idea"] }
        local kindRow = CreateFrame("Frame", nil, F.content)
        kindRow:SetSize(1, 26)
        local kindLabel = UI:CreateText(kindRow, L["Kind"], 12, C.text.r, C.text.g, C.text.b)
        kindLabel:SetPoint("LEFT", 0, 0)
        local kindPills = {}
        for _, id in ipairs(TK.KINDS) do
            local pill = UI:CreateButton(kindRow, KIND_TEXT[id], 40, UI.SP.HIT)
            pill:SetScript("OnClick", function() kind = id; errText = ""; F:Refresh() end)
            UI:SetButtonVariant(pill, "chip")
            pill:SetWidth(math.ceil(tonumber(pill.label:GetStringWidth()) or 30) + 22)
            pill.kind = id
            kindPills[#kindPills + 1] = pill
        end
        F:Sync(function() for _, pill in ipairs(kindPills) do UI:SetSelected(pill, pill.kind == kind) end end)
        F:Row(kindRow, { wide = true, place = function(_, w)
            local x = labelColumn(w) + 8
            for _, pill in ipairs(kindPills) do
                pill:ClearAllPoints()
                pill:SetPoint("LEFT", kindRow, "LEFT", x, 0)
                x = x + num(pill:GetWidth(), 60) + 6
            end
            return 26
        end })

        local WHY = {
            guild = L["You are not in a guild."], kind = L["Pick a kind."], subject = L["Write a subject."],
            body = L["Write your message."],
            many = string.format(L["You sent %d tickets in the last two days. Wait for the officers' answer on Discord."], TK.WAIT_MAX),
        }
        local subjectBox, bodyArea
        local function send()
            local item, why = TK:Send(kind, subjectBox:GetText(), bodyArea.edit:GetText())
            errText = item and "" or (WHY[why] or WHY.body)
            if item then
                subjectBox:SetText("")
                bodyArea.edit:SetText("")
                subjectBox:ClearFocus()
                bodyArea.edit:ClearFocus()
                GuildOS:Print(L["Your ticket is waiting for the companion's next upload. The officers' answer comes as a Discord DM."])
            end
            F:Refresh()
        end
        -- Enter in the subject goes on to the message; only the button sends (a half-written ticket never leaves).
        subjectBox = F:Field(L["Subject"], { w = 260, max = TK.SUBJECT_MAX, save = function() end })
        if subjectBox.saveButton then subjectBox.saveButton:Hide() end
        subjectBox:SetScript("OnEnterPressed", function() bodyArea.edit:SetFocus() end)

        local bodyRow = CreateFrame("Frame", nil, F.content)
        bodyRow:SetSize(1, 96)
        local bodyLabel = UI:CreateText(bodyRow, L["Message"], 12, C.text.r, C.text.g, C.text.b)
        bodyLabel:SetPoint("TOPLEFT", 0, -4)
        bodyLabel:SetJustifyH("LEFT")
        bodyArea = UI:CreateTextArea(bodyRow, 260, 96, { max = TK.BODY_MAX })
        -- Typing again clears the last refusal.
        local function typed(_, user)
            if user and errText ~= "" then errText = ""; F:Refresh() end
        end
        subjectBox:HookScript("OnTextChanged", typed)
        bodyArea.edit:HookScript("OnTextChanged", typed)
        F:Row(bodyRow, { wide = true, place = function(_, w)
            local lw = labelColumn(w)
            bodyLabel:SetWidth(lw)
            bodyArea:ClearAllPoints()
            bodyArea:SetPoint("TOPLEFT", bodyRow, "TOPLEFT", lw + 8, 0)
            bodyArea:SetWidth(math.max(120, w - lw - 8))
            return 96
        end })

        local err = F:Note("", { gap = 2, ink = C.danger, shown = function() return errText ~= "" end })
        F:Sync(function() err:SetText(errText) end)
        F:Buttons({ { L["Send to the officers"], send, w = 170 } }, { gap = 4 })

        local function waiting() return GuildOS:IsOnGuildDB() and TK:Waiting() or {} end
        local list = F:Note("", { gap = 4, shown = function() return #waiting() > 0 end })
        F:Sync(function()
            local lines = { L["Sent in the last two days (they reach the officers with the companion's next upload):"] }
            for _, item in ipairs(waiting()) do lines[#lines + 1] = "- " .. item.subject end
            list:SetText(table.concat(lines, "\n"))
        end)
    end

    -- Where the welcome's replay was: the help hub (Settings › Help, the title bar's "?") holds the tours,
    -- What's new and "Show tips again" now.
    if UI.RegisterTourAnchor then UI:RegisterTourAnchor("settings.roles", picker) end
end

UI.SCALE_MIN, UI.SCALE_MAX = 0.8, 1.5

PAGES.interface = function(F)
    F:Section(L["Appearance"])
    local scaleRow = CreateFrame("Frame", nil, F.content)
    scaleRow:SetSize(1, 34)
    local scaleLabel = UI:CreateText(scaleRow, L["UI scale"], 12, C.text.r, C.text.g, C.text.b)
    scaleLabel:SetPoint("LEFT", 0, 2)
    local scale = CreateFrame("Slider", "GuildOSScaleSlider", scaleRow, "OptionsSliderTemplate")
    -- Up to 150% (Discord, thanks Einstorm): the window is clamped to the screen at any scale.
    scale:SetMinMaxValues(UI.SCALE_MIN, UI.SCALE_MAX)
    scale:SetValueStep(0.05)
    scale:SetObeyStepOnDrag(true)
    -- The template's three texts, by the names it gives them.
    local function say(suffix, text)
        local fs = _G[(scale:GetName() or "") .. suffix]
        if fs then fs:SetText(text) end
    end
    say("Low", "80%")
    say("High", string.format("%d%%", UI.SCALE_MAX * 100))
    scale:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value * 20 + 0.5) / 20   -- snap to the 0.05 step
        GuildOS:SetSetting("uiScale", value)
        say("Text", string.format("%d%%", value * 100))
        UI:ApplyScale()
    end)
    F:Sync(function()
        local v = GuildOS:GetSetting("uiScale") or 1
        scale:SetValue(v)
        say("Text", string.format("%d%%", v * 100))
    end)
    F:Row(scaleRow, { wide = true, place = function(_, w)
        local lw = labelColumn(w)
        scale:ClearAllPoints()
        scale:SetPoint("LEFT", scaleRow, "LEFT", lw + 8, 2)
        scale:SetWidth(math.max(100, math.min(200, w - lw - 8 - 40)))
        return 34
    end })

    -- The skin (Core/Style.lua): the Hall's wood and parchment or the Gizmo's graphite and copper, one pill each.
    -- Read once at load (Style:Resolve, before anything is drawn), so it applies after a reload, as the font does.
    local skinRow = CreateFrame("Frame", nil, F.content)
    skinRow:SetSize(1, 26)
    local skinLabel = UI:CreateText(skinRow, L["Look"], 12, C.text.r, C.text.g, C.text.b)
    skinLabel:SetPoint("LEFT", 0, 0)
    local skinPills = {}
    for _, id in ipairs(GuildOS.Style.ORDER) do
        local pill = UI:CreateButton(skinRow, GuildOS.Style:Name(id), 40, UI.SP.HIT)
        pill:SetScript("OnClick", function()
            GuildOS.Style:Choose(id)
            markReload("skin", id ~= boot.skin)
            F:Refresh()
        end)
        UI:SetButtonVariant(pill, "chip")
        pill:SetWidth(math.ceil(tonumber(pill.label:GetStringWidth()) or 30) + 22)
        pill.skin = id
        skinPills[#skinPills + 1] = pill
    end
    F:Sync(function()
        local want = GuildOS.Style:WantsSkin()
        for _, pill in ipairs(skinPills) do UI:SetSelected(pill, pill.skin == want) end
    end)
    F:Row(skinRow, { wide = true, place = function(_, w)
        local x = labelColumn(w) + 8
        for _, pill in ipairs(skinPills) do
            pill:ClearAllPoints()
            pill:SetPoint("LEFT", skinRow, "LEFT", x, 0)
            x = x + num(pill:GetWidth(), 60) + 6
        end
        return 26
    end })
    F:Note(L["The Hall: wood and parchment. The Gizmo: the goblins' vault, flat, in graphite and copper. Applies after you reload the interface."])
    if UI.RegisterTourAnchor then UI:RegisterTourAnchor("settings.skin", skinRow) end

    -- The game's font, back as a choice (Discord 1556991354478010459): the addon's fonts stay the default; ticked,
    -- every text draws in the game's after a reload. Korean and Chinese clients always use the game's (#103).
    local fontCheck = F:Check(L["Use the game's font"],
        GuildOS.GameFontOnly and L["Your game's language needs its own font, so GuildOS always uses it."]
            or L["Draws GuildOS in the same font as the rest of the game. Applies after you reload the interface."],
        function() return GuildOS.Style:WantsGameFont() end,
        function(checked)
            GuildOS.Style:SetGameFont(checked)
            markReload("font", (checked and true or false) ~= boot.font)
        end,
        { enabled = function() return not GuildOS.GameFontOnly end })
    if UI.RegisterTourAnchor then UI:RegisterTourAnchor("settings.font", fontCheck) end

    -- Dark mode: ebony wood and a darker parchment with a light ink, the gold unchanged. Read once at load
    -- (Style:Resolve, before anything is drawn), so it applies after a reload, as the font does.
    F:Check(L["Dark mode"], L["Darker cards, in either look: ebony and dark parchment in the Hall, dark graphite in the Gizmo."],
        function() return GuildOS.Style:WantsDarkMode() end,
        function(checked)
            GuildOS.Style:SetDarkMode(checked)
            markReload("dark", (checked and true or false) ~= boot.dark)
        end)

    -- The order of day and month in every date Guild OS writes (Discord, thanks S4ro): the account's choice,
    -- ticked as the language writes it until changed.
    F:Check(L["Day before month in dates (dd/mm/yyyy)"], L["Off: month first (mm/dd/yyyy)."],
        function() return GuildOS:DayFirst() end,
        function(checked) GuildOS:SetDayFirst(checked) end)

    -- What's new at login after an update (Discord, thanks Xinta): the account's choice, on by default. Patches
    -- never open it; off, a new version does not either. Settings › Help keeps What's new and "Show tips again".
    F:Check(L["Show What's new after updates"],
        L["Opens What's new at login after a new version (never for a small fix). Off: read it any time in Settings › Help."],
        function() return not GuildOS.Onboarding or GuildOS.Onboarding:AutoWhatsNew() end,
        function(checked) if GuildOS.Onboarding then GuildOS.Onboarding:SetAutoWhatsNew(checked) end end)

    F:Section(L["In the game"])
    local minimapCheck = F:Check(L["Show minimap button"], nil,
        function() return GuildOS.IsMinimapShown and GuildOS:IsMinimapShown() end,
        function(checked) if GuildOS.SetMinimapShown then GuildOS:SetMinimapShown(checked) end end)
    if UI.RegisterTourAnchor then UI:RegisterTourAnchor("settings.minimap", minimapCheck) end
    -- The guildmates-in-your-zone dots on the minimap (#271, #449): where they really are.
    if GuildOS.GuildMap then
        F:Check(L["Show guildmates in your zone on the minimap"], nil,
            function() return GuildOS.GuildMap:IsMinimapDots() end,
            function(checked) GuildOS.GuildMap:SetMinimapDots(checked) end)
    end
    F:Check(L["Guild button opens GuildOS"], L["Off: the game's guild button opens the game's own guild window."],
        function() return GuildOS:IsGuildButtonHijacked() end,
        function(checked) GuildOS:SetSetting("hijackGuildButton", checked) end)
    -- Winter Veil's animations (guildos-web#662, #673): the snow over the window in December and the Winter Veil tab's
    -- embers and rays, one switch (saved as `snow`); and the tab's sounds. While it snows or the event is on.
    local veilOn = GuildOS.WinterVeil and GuildOS.WinterVeil:Event() ~= nil
    if GuildOS.Snow and (GuildOS.Snow:Phase() ~= "off" or veilOn) then
        F:Check(L["Winter Veil animations"], L["Off: no snow, embers or rays on the GuildOS window."],
            function() return GuildOS.Snow:Enabled() end,
            function(checked) GuildOS.Snow:SetEnabled(checked) end)
    end
    if veilOn then
        F:Check(L["Winter Veil sounds"], L["Off: the Winter Veil tab plays no sound."],
            function() return GuildOS:GetSetting("veilSounds") ~= false end,
            function(checked) GuildOS:SetSetting("veilSounds", checked and true or false) end)
    end
    -- Alt-click an item to open its recipe in the Crafts tab (#415).
    if GuildOS.CraftOrders then
        F:Check(L["Alt-click an item to open its recipe in Crafts"],
            L["Never while the auction house, mail, trade, a vendor or the guild bank is open."],
            function() return GuildOS:GetSetting("altClickCrafts") ~= false end,
            function(checked) GuildOS:SetSetting("altClickCrafts", checked) end)
    end
    -- The crafts' shopping list beside the auction house and vendors (#766).
    if GuildOS.CraftShopping then
        F:Check(L["Shopping list at the auction house and at vendors"],
            L["Opens beside them while your craft orders miss materials. Nothing is bought without your click."],
            function() return GuildOS.CraftShopping:Enabled() end,
            function(checked)
                GuildOS:SetSetting("craftShopping", checked and true or false)
                GuildOS.CraftShopping:Refresh()
            end)
    end

    -- Guild lines on item tooltips (crafters, wishlist, soft reserves), issue #39. Shift is
    -- remembered while the lines are off, so turning them back on keeps it.
    local shiftPref = GuildOS:GetSetting("itemTooltip") == "shift"
    local function tooltipsOn() return GuildOS:GetSetting("itemTooltip") ~= "off" end
    F:Check(L["Guild info on item tooltips"], L["Who crafts it, who wishes for it and who reserved it."],
        tooltipsOn,
        function(checked)
            GuildOS:SetSetting("itemTooltip", not checked and "off" or (shiftPref and "shift" or "always"))
        end)
    F:Check(L["Only while holding Shift"], nil,
        function() return shiftPref end,
        function(checked)
            shiftPref = checked
            if tooltipsOn() then GuildOS:SetSetting("itemTooltip", checked and "shift" or "always") end
        end,
        { indent = SUB_INDENT, enabled = tooltipsOn })
    -- The guild bank (issue #380): how many the bank holds, on the item's tooltip, and the bar under
    -- the game's bank. Where the client has a guild bank.
    if GuildOS.GuildBank and GuildOS.GuildBank:Available() then
        F:Check(L["Guild bank count on item tooltips"], L["How many the guild bank holds, and what it still needs."],
            function() return GuildOS:GetSetting("gbankTooltip") ~= false end,
            function(checked) GuildOS:SetSetting("gbankTooltip", checked) end,
            { indent = SUB_INDENT, enabled = tooltipsOn })
        F:Check(L["GuildOS bar under the guild bank"], L["Organize the tab you are on, or every tab your rank may, from the bank itself."],
            function() return GuildOS:GetSetting("gbankBar") ~= false end,
            function(checked) GuildOS:SetSetting("gbankBar", checked) end)
    end
    -- The GuildOS Score (issue #756), WoW: Forever only.
    if GuildOS.GearScore then
        F:Check(L["GuildOS Score on player tooltips"], L["How well a level 60's gear fits their spec. Somebody without GuildOS is inspected while your mouse stays on them, never in combat."],
            function() return GuildOS:GetSetting("scoreTooltip") ~= false end,
            function(checked) GuildOS:SetSetting("scoreTooltip", checked) end)
        F:Check(L["GuildOS Score on item tooltips"], L["How many points your own score would gain or lose with the item."],
            function() return GuildOS:GetSetting("scoreItemTooltip") ~= false end,
            function(checked) GuildOS:SetSetting("scoreItemTooltip", checked) end)
    end
end

PAGES.chat = function(F, isOfficer)
    -- Guild and officer chat annotations: a personal display preference (Modules/ChatTweaks.lua).
    local function ct() return GuildOS.db.chatTweaks or {} end
    local function setCt(key)
        return function(checked) if GuildOS.db.chatTweaks then GuildOS.db.chatTweaks[key] = checked end end
    end
    local function annotating() return ct().enabled and true or false end
    F:Section(L["Guild chat"])
    F:Check(L["Annotate guild chat (class icon, level, alt tag)"], nil, annotating, setCt("enabled"))
    F:Check(L["Class icon"], nil, function() return ct().classIcon ~= false end, setCt("classIcon"),
        { indent = SUB_INDENT, enabled = annotating })
    F:Check(L["Level"], nil, function() return ct().level ~= false end, setCt("level"),
        { indent = SUB_INDENT, enabled = annotating })
    F:Check(L["Alt tag"], nil, function() return ct().altTag ~= false end, setCt("altTag"),
        { indent = SUB_INDENT, enabled = annotating })
    -- Guild Roster Manager's tag (#269).
    F:Check(L["Short tag: [M] on a main, [Main] on an alt"], nil, function() return ct().altShort end, setCt("altShort"),
        { indent = 2 * SUB_INDENT, enabled = function() return annotating() and ct().altTag ~= false end })
    -- The officers' nickname, and the same prefix in whispers, party and raid from guild members (#429).
    F:Check(L["Nickname (officers)"], nil, function() return ct().nick ~= false end, setCt("nick"),
        { indent = SUB_INDENT, enabled = annotating })
    -- The guild's leaders tagged (#683): one tag a member, the highest; each tag's text the player's own.
    F:Check(L["Role tag: Guild Master, officer, raid lead"], L["From the guild's ranks and the cores' leaders. Empty a tag's text to hide it."],
        function() return ct().roleTag ~= false end,
        function(checked)
            if GuildOS.db.chatTweaks then GuildOS.db.chatTweaks.roleTag = checked end
            if GuildOS.ChatTweaks then GuildOS.ChatTweaks:Invalidate() end
        end,
        { indent = SUB_INDENT, enabled = annotating })
    local CT = GuildOS.ChatTweaks
    if CT and CT.ROLES then
        local ROLE_LABEL = { gm = L["Guild Master tag:"], officer = L["Officer tag:"], rl = L["Raid lead tag:"] }
        for _, role in ipairs(CT.ROLES) do
            F:Field(ROLE_LABEL[role], { w = 80, max = CT.ROLE_MAX, indent = 2 * SUB_INDENT,
                get = function() return CT.RoleText(role, ct()) end,
                save = function(box) CT:SetRoleText(role, box:GetText()) end,
                shown = function() return annotating() and ct().roleTag ~= false end })
        end
    end
    F:Check(L["Also in whispers from guild members"], nil, function() return ct().whisper == true end, setCt("whisper"),
        { indent = SUB_INDENT, enabled = annotating })
    F:Check(L["Also in party and raid chat"], nil, function() return ct().group == true end, setCt("group"),
        { indent = SUB_INDENT, enabled = annotating })
    -- The guild family's shared /g (site spec 127): the other guilds' lines in ours, on unless the player hides them.
    local Fam = GuildOS.Family
    if Fam then
        -- Sending a player to another guild of the family (Family:Forward): whether they are whispered where they
        -- go. Off by default; only a family officer sends, so only they see it.
        F:Check(L["Whisper the player when I send them to a family guild"],
            L["They read which guild of the family invites them, and that it will be soon."],
            function() return GuildOS.Family:ForwardWhispers() end, function(checked) GuildOS.Family:SetForwardWhispers(checked) end,
            { shown = function() return GuildOS.Family:Active() and GuildOS.Family:CanForward() end })
        -- Its text, the guild's: %s our guild, then theirs; empty for the default (Family:WhisperFor).
        F:Field(L["Whisper text:"], { w = 360, max = Fam.WHISPER_MAX, indent = SUB_INDENT,
            hint = L["%s: our guild, then theirs. Empty: the default."],
            get = function() return GuildOS.Family:WhisperTemplate() or "" end,
            save = function(box) GuildOS.Family:SetWhisperTemplate(box:GetText()) end,
            shown = function() return GuildOS.Family:Active() and GuildOS.Family:CanForward() end })
    end

    -- Where the allied and family guilds' /g is drawn (#540): every chat window that shows /g, or the one the player
    -- names. A chat addon with its own window (Chattynator, Ellesmere Chat) is read by AllianceLink.DrawGuildLine.
    local function alliedShown()
        local link, fam = GuildOS.AllianceLink, GuildOS.Family
        return (link and link:Active()) or (fam and fam:Active()) or false
    end
    if GuildOS.AllianceChat then
        -- Two chats since #618, each routed on its own, per character: with /g, a chat window, or hidden. A click
        -- moves to the next; "New chat window" opens one named for the chat and sends it there (user-preferences).
        local Chat = GuildOS.AllianceChat
        local function famShown() return GuildOS.Family ~= nil and GuildOS.Family:Active() end
        local function allyShown() return GuildOS.AllianceLink ~= nil and GuildOS.AllianceLink:Active() end
        local routeOut = {}
        for _, chat in ipairs({ "family", "alliance" }) do
            local shown = chat == "family" and famShown or allyShown
            routeOut[chat] = F:Buttons({
                { Chat:RouteLabel(chat), function() Chat:NextRoute(chat); F:Refresh() end, w = 260 },
                { L["New chat window"], function()
                    local id, err = Chat:NewWindowFor(chat)
                    if not id and err then GuildOS:Print(err) end
                    F:Refresh()
                end },
            }, { shown = shown })
            -- A right click goes back, the tooltip says the order (AllianceChat.WireRouteButton).
            Chat.WireRouteButton(routeOut[chat][1], chat, function() F:Refresh() end)
            F:Note(L["You will not see this chat."], { shown = function() return shown() and Chat:Route(chat) == "off" end })
        end
        F:Sync(function()
            for chat, out in pairs(routeOut) do out[1].label:SetText(Chat:RouteLabel(chat)) end
        end)
        F:Note(L["Each chat shows with /g by default, every line tagged with where it came from. A click sends it to a chat window or hides it, on this character only. With Chattynator a number is its window; with Ellesmere Chat the lines are printed where it shows them. Also /gos ally gframe."],
            { shown = alliedShown })
        -- The guild's name in front of each allied and family /g line (#589): full, a short code or none, with a line
        -- showing how it will read, so the player sees the choice before the next line comes in.
        local tagOut = F:Buttons({ { GuildOS.AllianceChat:GuildTagLabel(), function()
            GuildOS.AllianceChat:NextGuildTag()
            F:Refresh()
        end, w = 260 } }, { shown = alliedShown })
        local preview = F:Note("", { shown = alliedShown })
        F:Sync(function()
            tagOut[1].label:SetText(GuildOS.AllianceChat:GuildTagLabel())
            if preview and preview.SetText then
                local sample = L["Allied guild"]
                -- An allied guild this client knows, so the preview names a real one; else the generic name.
                local A = GuildOS.Alliance
                local ok, list = pcall(function() return A and A.Guilds and A:Guilds() end)
                if ok and type(list) == "table" then
                    for _, g in ipairs(list) do
                        if not g.mine and type(g.name) == "string" and g.name ~= "" then sample = g.name break end
                    end
                end
                local tag = GuildOS.AllianceChat:TagFor(sample)
                preview:SetText(string.format(L["Preview: %s"], (tag and ("[" .. tag .. "] ") or "") .. L["Name: hello!"]))
            end
        end)
        -- Chattynator's tab of guild chat alone takes no addon lines until GuildOS is ticked in its filter.
        local function chattyWarning()
            local link = GuildOS.AllianceLink
            return link and link.ChattyWarning and link.ChattyWarning() or nil
        end
        local warn = F:Note("", { shown = function() return alliedShown() and chattyWarning() ~= nil end })
        F:Sync(function()
            local tab = chattyWarning()
            if tab and warn and warn.SetText then
                warn:SetText(string.format(L["Chattynator: its %s tab hides addon lines. Tick GuildOS in that tab's filter to see allied /g there."], tab))
            end
        end)
    end

    -- Mentions (issue #59): what /gos mentions sets. Personal, never synced.
    local mcfg = GuildOS.db.mentions
    if mcfg then
        F:Section(L["Mentions"])
        local function alerting() return mcfg.enabled and true or false end
        local function mention(label, key, officerOnly)
            if officerOnly and not isOfficer then return end
            F:Check(label, nil, function() return mcfg[key] end, function(checked) mcfg[key] = checked end,
                key ~= "enabled" and { indent = SUB_INDENT, enabled = alerting } or nil)
        end
        mention(L["Alert me when my name or a watch-word comes up in chat"], "enabled")
        mention(L["My own name"], "ownName")
        mention(L["Guild chat"], "guild")
        mention(L["Officer chat"], "officer", true)
        mention(L["When somebody calls the officers in guild chat (officers only)"], "officerCall", true)
        mention(L["Play a sound"], "sound")

        F:Field(L["Watch-words:"], { w = 160, max = 40, saveText = L["Add"], hint = L["Click a word to remove it."],
            indent = SUB_INDENT, labelW = 120,
            save = function(box)
                mcfg.watchWords = mcfg.watchWords or {}
                local status = GuildOS.Mentions:_AddWatchWord(mcfg.watchWords, box:GetText())
                if status == "ok" then
                    box:SetText("")
                    F:Refresh()
                elseif status == "short" then
                    GuildOS:Print(L["Watch-words must be at least 3 characters."])
                else
                    GuildOS:Print(L["Already watching: |cffFFFFFF"] .. strtrim(box:GetText()):lower() .. "|r")
                end
            end })

        -- One chip per watch-word, up to WORD_MAX; clicking one removes it.
        local WORD_MAX = 9
        local function words() return mcfg.watchWords or {} end
        local chipRow = CreateFrame("Frame", nil, F.content)
        chipRow:SetSize(1, 20)
        local chips = {}
        for i = 1, WORD_MAX do
            local b = UI:CreateButton(chipRow, "", 130, 20)
            b:SetScript("OnClick", function(self)
                GuildOS.Mentions:_RemoveWatchWord(mcfg.watchWords, self._word)
                F:Refresh()
            end)
            chips[i] = b
        end
        F:Sync(function()
            local list = words()
            for i, b in ipairs(chips) do
                b._word = list[i]
                if list[i] then UI:SetChipText(b, list[i], 130) end
                b:SetShown(list[i] ~= nil)
            end
        end)
        F:Row(chipRow, { indent = SUB_INDENT, gap = 6, shown = function() return #words() > 0 end,
            place = function(_, w)
                local x, y = 0, 0
                for _, b in ipairs(chips) do
                    if b:IsShown() then
                        if x > 0 and x + 130 > w then x, y = 0, y + 24 end
                        b:ClearAllPoints()
                        b:SetPoint("TOPLEFT", chipRow, "TOPLEFT", x, -y)
                        x = x + 136
                    end
                end
                chipRow:SetHeight(y + 20)
                return y + 20
            end })
        local more = F:Note("", { indent = SUB_INDENT, shown = function() return #words() > WORD_MAX end })
        F:Sync(function()
            local n = #words()
            more:SetText(n > WORD_MAX and string.format(L["+%d more (/gos mentions list)"], n - WORD_MAX) or "")
        end)
        F:Buttons({
            { L["Recent mentions"], function() GuildOS.Mentions:PrintLog() end },
            { L["Clear watch-words"], function()
                GuildOS.Dialogs["GUILDOS_CLEAR_WORDS"] = GuildOS.Dialogs["GUILDOS_CLEAR_WORDS"] or {
                    text = L["Clear every watch-word?"], button1 = L["Clear watch-words"], button2 = L["Cancel"], danger = true, irreversible = true,
                    OnAccept = function(self)
                        GuildOS.Mentions:HandleCommand({ "clearwords" })
                        if self and self.data and self.data.after then self.data.after() end
                    end,
                    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
                }
                GuildOS:ShowDialog("GUILDOS_CLEAR_WORDS", nil, nil, { after = function() F:Refresh() end })
            end },
        }, { indent = SUB_INDENT })
    end

    if GuildOS.db.lfgPrefs then
        F:Section(L["Groups"])
        F:Check(L["Tell me when a guildmate posts on the LFG board"], nil,
            function() return GuildOS.db.lfgPrefs.notify end,
            function(checked) GuildOS.db.lfgPrefs.notify = checked end)
        -- The notice for every player (#449): a group that needs my role at my level, or is for a quest in my log.
        F:Check(L["Tell me when a group fits (my role, or a quest in my log)"], nil,
            function() return GuildOS.db.lfgPrefs.toast ~= false end,
            function(checked) GuildOS.db.lfgPrefs.toast = checked and true or false end)
    end
end

-- One module's cell: its switch, where it lives, what it does, and "reload" when it needs one.
local function moduleCell(F, holder, def)
    local cell = CreateFrame("Frame", nil, holder)
    cell:SetSize(300, 40)
    local label = def.label
    local host = def.opens and UI:GetFeature(def.opens[1])
    if host then label = string.format(L["%s (in %s)"], def.label, host.label) end
    local needsReload = def.restart or (def.module and not def.tab)

    local f = checkbox(cell, label, 18)
    f:SetPoint("TOPLEFT", 0, 0)
    if f.label then
        f.label:SetPoint("RIGHT", f, "RIGHT", 0, 0)
        f.label:SetJustifyH("LEFT")
        f.label:SetWordWrap(false)
    end
    -- "reload" right after the label, inside the cell (#449): the switch is as wide as its label, the
    -- badge beside it; a label too long for the cell is cut before the badge.
    local badge = needsReload and UI:CreateBadge(cell, L["reload"]) or nil
    if badge then badge:SetPoint("LEFT", f, "RIGHT", 6, 0) end
    function cell:Relayout(w)
        local textW = math.ceil(num(f.label and f.label.GetStringWidth and f.label:GetStringWidth(), 0))
        local room = w - (badge and (num(badge:GetWidth(), 50) + 6) or 0)
        f:SetWidth(math.max(40, math.min(room, 22 + 6 + textW + 2)))
    end
    cell:Relayout(300)
    local desc = UI:CreateText(cell, TAB_DESC[def.id] or def.desc or "", 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    desc:SetPoint("TOPLEFT", cell, "TOPLEFT", NOTE_INDENT, -21)
    desc:SetPoint("RIGHT", cell, "RIGHT", 0, 0)
    desc:SetJustifyH("LEFT")
    desc:SetWordWrap(false)

    if boot.modules[def.id] == nil then boot.modules[def.id] = GuildOS:IsFeatureEnabled(def.id) and true or false end
    f.checkbox.onChanged = function(_, checked)
        checked = checked and true or false
        GuildOS:SetFeatureEnabled(def.id, checked)
        GuildOS:Print(def.label .. (checked and L[" |cff00ff00enabled|r."] or L[" |cffFF4444disabled|r."]))
        if def.id == "lootMaster" and GuildOS.LootMaster and GuildOS.LootMaster.SetEnabled then
            GuildOS.LootMaster:SetEnabled(checked)
        end
        -- Tabs build lazily and toggle live; a background module registers its events at load.
        if needsReload then markReload("module:" .. def.id, checked ~= boot.modules[def.id]) end
    end
    F:Sync(function() f.checkbox:SetChecked(GuildOS:IsFeatureEnabled(def.id)) end)
    return cell
end

PAGES.modules = function(F)
    -- AllFeatures, not VisibleFeatures: a disabled feature keeps its switch, or nothing turns it back
    -- on. `core` ones have none: turning Settings or Roster off would lock the player out.
    local tabs, background = {}, {}
    for _, def in ipairs(UI:AllFeatures(nil)) do
        if not def.core then
            if def.tab or def.opens then tabs[#tabs + 1] = def else background[#background + 1] = def end
        end
    end
    local function cell(holder, def) return moduleCell(F, holder, def) end
    F:Section(L["Window tabs"], nil, { span = true })
    F:Note(L["Turning one off hides it; nothing is deleted."], { gap = 6 })
    F:Grid(cell, tabs, 40, { gap = 12 })
    if #background > 0 then
        F:Section(L["In the background"], nil, { span = true })
        F:Note(L["These run without a tab of their own."], { gap = 6 })
        F:Grid(cell, background, 40, { gap = 12 })
    end
end

-- Officers change these for the whole guild; members read what applies.
PAGES.rules = function(F, isOfficer)
    local S = GuildOS.db.settings
    F:Note(isOfficer and L["These apply to the whole guild: a change goes to every member running GuildOS."]
        or L["Only officers change these. This is what applies in your guild now."], { gap = 0 })

    local numRanks = GuildControlGetNumRanks and GuildControlGetNumRanks() or 0
    local function rankName(idx)   -- 0-based, as GuildOS stores ranks
        local n = GuildControlGetRankName and GuildControlGetRankName(idx + 1)
        return (n and n ~= "") and n or (L["Rank "] .. idx)
    end

    -- Who is an officer (issue #81): the guild's threshold, rank 0 (the guild master) always in.
    local officerCard = F:Section(L["Who is an officer in GuildOS"])
    if UI.RegisterTourAnchor then UI:RegisterTourAnchor("settings.officerRanks", officerCard) end
    -- What the game says (#464): the ranks from 0, without a gap, that may read officer chat. Read when the
    -- page draws and on each refresh: ten flag reads at most.
    local function detectedLine()
        local n = GuildOS:GameOfficerMaxRank()
        if n == nil then n = GuildOS:DetectOfficerMaxRank() end
        if n == nil then return L["The game doesn't say here which ranks can read officer chat: choose them below."] end
        return string.format(L["Detected from the game: ranks 0–%d can read officer chat."], n)
    end
    local function modeLine()
        if GuildOS:IsOfficerMaxRankManual() then return L["Set by hand, so the game's officer chat permission is not used."] end
        return L["Follows the game's officer chat permission until an officer sets the ranks by hand."]
    end
    if numRanks > 0 then
        local det = F:Note(detectedLine(), { gap = 0 })
        local mode = F:Note(modeLine(), { gap = 2 })
        F:Sync(function() det:SetText(detectedLine()); mode:SetText(modeLine()) end)
    end
    if numRanks == 0 then
        F:Note(L["Guild rank info not available. Open the Guild panel first."])
    elseif isOfficer then
        -- Back to the game's permission: an officer's click, so it replaces the hand-set ranks everywhere.
        F:Buttons({ { L["Use the game's officer chat permission"], function()
            local wasOfficer = GuildOS:IsOfficer()
            if not GuildOS:UseGameOfficerRanks() then return end
            if GuildOS:IsOfficer() ~= wasOfficer then markReload("officer", true) end
            GuildOS:Print(L["Officer threshold: ranks 0-"] .. S.officerMaxRank .. " (" .. rankName(S.officerMaxRank) .. L[" and above are officers)."])
            F:Refresh()
        end, w = 280 } }, { gap = 6, shown = function()
            return GuildOS:IsOfficerMaxRankManual() and (GuildOS:GameOfficerMaxRank() or GuildOS:DetectOfficerMaxRank()) ~= nil
        end })
        -- Set before the threshold was the guild's, a choice was never stamped, so nobody sends it:
        -- one click shares it as it is. Only a choice, not the default: an officer who never ticked
        -- anything and has not heard the guild's yet would otherwise overwrite it.
        if GuildOS:IsOfficerMaxRankManual() and not S.officerMaxRankAt then
            local share
            share = F:Buttons({ { L["Share these ranks with the guild"], function(self)
                GuildOS:SetOfficerMaxRank(S.officerMaxRank or 1)
                self:Hide()
                F:Refresh()
            end, w = 220 } }, { shown = function() return GuildOS:IsOfficerMaxRankManual() and not S.officerMaxRankAt and share[1]:IsShown() end })
        end
        for i = 0, numRanks - 1 do
            local isGM = i == 0
            F:Check(rankName(i), isGM and L["Always an officer."] or nil,
                function() return i <= (S.officerMaxRank or 1) end,
                function(checked)
                    -- Ticking a rank takes every rank above it; unticking one drops every rank below it.
                    local newMax = checked and math.max(i, S.officerMaxRank or 0) or math.max(0, i - 1)
                    local wasOfficer = GuildOS:IsOfficer()
                    -- No longer an officer (a change from elsewhere, the panel still open): nothing changed.
                    if not GuildOS:SetOfficerMaxRank(newMax) then return end
                    -- Ticking one's own rank off ends one's officer modules, at the next reload.
                    if GuildOS:IsOfficer() ~= wasOfficer then markReload("officer", true) end
                    GuildOS:Print(L["Officer threshold: ranks 0-"] .. newMax .. " (" .. rankName(newMax) .. L[" and above are officers)."])
                end,
                { enabled = function() return not isGM end, gap = 6 })
        end
        F:Note(L["Change takes effect immediately. Reload UI required to reload officer modules."], { gap = 8 })
    else
        F:Value(L["Officers"], function()
            local names = {}
            for i = 0, math.min(S.officerMaxRank or 1, numRanks - 1) do names[#names + 1] = rankName(i) end
            return table.concat(names, ", ")
        end)
    end

    -- Who creates calendar events (issue #283) and of which kinds (#308).
    F:Section(L["Calendar events"])
    local function whoCreates()
        local max = GuildOS:EventMaxRank()
        if max <= (S.officerMaxRank or 1) then return L["Officers"] end
        return string.format(L["Up to %s"], rankName(max))
    end
    if isOfficer then
        local whoRow = CreateFrame("Frame", nil, F.content)
        whoRow:SetSize(1, 24)
        local whoLabel = UI:CreateText(whoRow, L["Who creates events:"], 12, C.text.r, C.text.g, C.text.b)
        whoLabel:SetPoint("LEFT", 0, 0)
        local whoBtn = UI:CreateButton(whoRow, "", 180, 24)
        -- Each click moves one rank further, then back to the officers.
        whoBtn:SetScript("OnClick", function()
            local officers = S.officerMaxRank or 1
            local last = (GuildControlGetNumRanks and GuildControlGetNumRanks() or 10) - 1
            local nextMax = GuildOS:EventMaxRank() + 1
            if nextMax > last then nextMax = officers end
            if GuildOS:SetEventMaxRank(nextMax) then F:Refresh() end
        end)
        F:Sync(function() whoBtn.label:SetText(whoCreates()) end)
        F:Row(whoRow, { wide = true, place = function(_, w)
            local lw = labelColumn(w)
            whoLabel:SetWidth(lw)
            whoBtn:ClearAllPoints()
            whoBtn:SetPoint("LEFT", whoRow, "LEFT", lw + 8, 0)
            return 24
        end })
    else
        F:Value(L["Who creates events:"], whoCreates)
    end
    local Cal = GuildOS.Calendar
    if Cal and Cal.KINDS then
        local function isOpen(k)
            local open = Cal:MemberKinds()
            return open == nil or open[k] == true
        end
        if isOfficer then
            F:Note(L["Event types non-officers may create:"], { gap = 10 })
            local boxes = {}
            local function ticked()
                local list = {}
                for _, b in ipairs(boxes) do
                    if b.checkbox:GetChecked() then list[#list + 1] = b.kind end
                end
                return list
            end
            F:Grid(function(holder, k)
                local kb = checkbox(holder, Cal:KindLabel(k), 18)
                kb.kind = k
                kb.checkbox.onChanged = function(box)
                    -- No longer an officer (a change from elsewhere, the panel still open): the tick goes back.
                    if not Cal:SetMemberKinds(ticked()) then box:SetChecked(not box:GetChecked()) end
                end
                F:Sync(function() kb.checkbox:SetChecked(isOpen(k)) end)
                boxes[#boxes + 1] = kb
                return kb
            end, Cal.KINDS, 18, { gap = 6, colW = 130 })
            F:Note(L["Officers can always create every type."], { gap = 6 })
        else
            F:Value(L["Event types non-officers may create:"], function()
                local names = {}
                for _, k in ipairs(Cal.KINDS) do
                    if isOpen(k) then names[#names + 1] = Cal:KindLabel(k) end
                end
                return #names > 0 and table.concat(names, ", ") or L["None"]
            end)
        end
    end

    -- The guild's attendance weights (issue #55): what a raid outside any core scores with, and what a
    -- core takes when it set none of its own (Raids > Cores). 0 turns one off.
    local RT = GuildOS.RaidTracker
    if RT then
        F:Section(L["Attendance"])
        F:Note(L["Attendance penalties (base score = 100, 0 turns one off):"], { gap = 0 })
        F:Note(L["For raids outside a core, and for every core that set none of its own."])
        local penalties = {
            { key = "LATE",       label = L["Late (missed first snapshot)"] },
            { key = "LEFT_EARLY", label = L["Left Early (missed last snapshot)"] },
        }
        -- Consumables are checked only where the checker exists (TBC, ADR-0014; issue #184).
        if GuildOS.ConsumableChecker then
            penalties[#penalties + 1] = { key = "NO_CONSUMES", label = L["No Consumables (<50% snapshots)"] }
        end
        local function penalty(key) return RT:GetPenalties("")[key] end
        if isOfficer and GuildOS.CoreManager then
            for i, p in ipairs(penalties) do
                F:Field(p.label, { w = 44, max = 3, numeric = true, gap = i == 1 and 10 or nil,
                    get = function() return penalty(p.key) end,
                    save = function(box)
                        local val = tonumber(box:GetText())
                        if not val then   -- an empty box is a slip, not "off": 0 is typed
                            box:SetText(tostring(penalty(p.key)))
                            return
                        end
                        GuildOS.CoreManager:SetPenalty(p.key, val, "")
                        RT:RebuildAttendanceFromSessions()
                        box:SetText(tostring(penalty(p.key)))
                        GuildOS:Print(L["Attendance penalty saved."])
                    end })
            end
            F:Buttons({ { L["Turn penalties off"], function()
                for _, p in ipairs(penalties) do GuildOS.CoreManager:SetPenalty(p.key, 0, "") end
                RT:RebuildAttendanceFromSessions()
                GuildOS:Print(L["Attendance penalties are off."])
                F:Refresh()
            end, w = 170 } })
            -- The raid group the next session is tagged with; Raids > Cores sets it too.
            F:Field(L["Raid Group:"], { w = 160, max = 64, hint = L["Ex: Core 1, Core 2"], gap = 14,
                get = function() return GuildOS.db.raidTracker and GuildOS.db.raidTracker.currentGroupTag or "" end,
                save = function(box)
                    local name = strtrim(box:GetText())
                    RT:SetGroupTag(name)
                    if name ~= "" then
                        GuildOS:Print(L["Raid group set: "] .. "|cff9966FF" .. name .. "|r")
                    else
                        GuildOS:Print(L["Raid group removed."])
                    end
                end })
        else
            for i, p in ipairs(penalties) do
                F:Value(p.label, function()
                    local v = penalty(p.key)
                    return v > 0 and ("-" .. v) or "0"
                end, { numeric = true, gap = i == 1 and 10 or nil })
            end
        end
    end

    -- WoW: Forever: the item level a 60 needs to be ready without a warning (issue #206).
    if not GuildOS.Client.isAnniversary and not GuildOS.Client.isRetail and GuildOS.Readiness then
        F:Section(L["Readiness"])
        if isOfficer then
            F:Field(L["Minimum item level for a level 60:"], { w = 50, max = 3, numeric = true,
                get = function() return GuildOS.Readiness:GetMinIlvl() end,
                save = function(box)
                    GuildOS.Readiness:SetMinIlvl(tonumber(box:GetText()))
                    box:SetText(tostring(GuildOS.Readiness:GetMinIlvl() or ""))
                end })
            F:Note(L["Empty: no minimum. Below it, a 60 still counts, with a warning."])
            -- The founding letter, for after the prompt was put away (issue #208): the GM records, an
            -- officer suggests.
            if GuildOS.Founding and GuildOS:IsFeatureEnabled("founding") then
                F:Buttons({ { GuildOS.Founding:IsGM() and L["Record founding"] or L["Suggest founding date to your GM"],
                    function() GuildOS:ShowFoundingLetter(false) end, w = 240 } }, { gap = 12 })
            end
        else
            F:Value(L["Minimum item level for a level 60:"], function()
                return GuildOS.Readiness:GetMinIlvl() or L["None"]
            end, { numeric = true })
        end
    end

    -- The guild bank's tax (Ley): the Guild Master sets it, everybody reads it. Off (0) by default.
    if GuildOS.GuildBank and GuildOS.GuildBank.TaxRate and GuildOS:IsFeatureEnabled("bank") then
        local B = GuildOS.GuildBank
        F:Section(L["Guild bank tax"])
        if GuildOS.Compat.IsGuildLeader() then
            local taxBox = F:Field(L["Tax on each withdrawal (%):"], { w = 50, max = 2, numeric = true,
                get = function() return B:TaxRate() > 0 and B:TaxRate() or "" end,
                save = function(box)
                    if not B:SetTax(tonumber(box:GetText()) or 0) then
                        GuildOS:Print(string.format(L["The bank tax is a whole number from 0 to %d."], B.TAX_MAX))
                    end
                    box:SetText(B:TaxRate() > 0 and tostring(B:TaxRate()) or "")
                end })
            if UI.RegisterTourAnchor then UI:RegisterTourAnchor("settings.bankTax", taxBox) end   -- the tour (UI/Tour.lua)
        else
            F:Value(L["Tax on each withdrawal (%):"], function()
                return B:TaxRate() > 0 and B:TaxRate() or L["Off"]
            end, { numeric = true })
        end
        -- Where an item's value comes from (#555): the Guild Master picks, everybody reads it.
        local SRC_LABEL = { auto = L["Auction, else vendor"], auction = L["Auction only"], vendor = L["Vendor only"] }
        if GuildOS.Compat.IsGuildLeader() and B.SetTaxSource then
            local btns
            local list = {}
            for _, key in ipairs(B.TAX_SOURCES) do
                list[#list + 1] = { SRC_LABEL[key], function()
                    B:SetTaxSource(key)
                    F:Refresh()
                end, w = 150 }
            end
            F:Value(L["Price each item at:"], function() return "" end)
            btns = F:Buttons(list, { gap = 4 })
            F:Sync(function()
                local on = B:TaxSource()
                for i, key in ipairs(B.TAX_SOURCES) do
                    if btns[i] and UI.SetSelected then UI:SetSelected(btns[i], key == on) end
                end
            end)
        elseif B.TaxSource then
            F:Value(L["Price each item at:"], function() return SRC_LABEL[B:TaxSource()] end)
        end
        F:Note(L["Each item taken out owes the guild this share of its value: the auction price from Auctionator or TSM, or the vendor price, as chosen above. A value is fixed when the item is taken out. A gold deposit pays it back. Empty or 0: off."])
    end

    -- !note (issue #59): members set their public note by typing !note in guild chat, and a client that
    -- can edit notes applies it. TBC Anniversary only (audit B11).
    if isOfficer and GuildOS.Client.isAnniversary then
        F:Section(L["The !note command"])
        F:Check(L["Apply !note requests from guild chat on this client"],
            L["Members set their public note by typing !note in guild chat."],
            function() return GuildOS.db.noteCommand and GuildOS.db.noteCommand.enabled end,
            function(checked)
                if GuildOS.db.noteCommand then GuildOS.db.noteCommand.enabled = checked end
            end)
    end
end

PAGES.data = function(F, isOfficer)
    F:Section(L["Your data"])
    F:Buttons({
        { L["Export Data"], function() if GuildOS.ShowExportChooser then GuildOS:ShowExportChooser() end end, w = 140 },
    })
    -- A backup and its restore are the guild's whole database, not "your data" (audit D11); the restore asks first.
    F:Section(L["Whole guild database"])
    F:Buttons({
        { L["Backup"], function() if GuildOS.Backup then GuildOS.Backup:ShowExport() end end, w = 120 },
        { L["Restore"], function() if GuildOS.Backup then GuildOS.Backup:ShowRestore() end end, w = 120 },
    })
    F:Note(L["Export/import all GuildOS data for this guild"], { gap = 6 })

    -- Every guild database this account keeps (memoria.md): all of them load at every login. One the player
    -- no longer needs is deleted here, behind a confirmation, never the one in use, never on its own. A fixed
    -- set of rows filled on each refresh, so the page keeps its shape (the memory audit's rule).
    local GUILD_DB_ROWS = 8
    F:Section(L["Guild data on this account"])
    F:Note(L["Each guild a character of this account was in keeps its own GuildOS data, and all of it loads at every login."], { gap = 2 })
    local dbList = {}
    F:Sync(function() dbList = GuildOS.GuildDatabases and GuildOS:GuildDatabases() or {} end)
    local function sizeText(bytes) return GuildOS.GuildDBSizeText(bytes) end
    for i = 1, GUILD_DB_ROWS do
        local holder = CreateFrame("Frame", nil, F.content)
        holder:SetSize(1, 26)
        local label = UI:CreateText(holder, "", 12, C.text.r, C.text.g, C.text.b)
        label:SetPoint("LEFT", 0, 0)
        label:SetJustifyH("LEFT")
        label:SetWordWrap(false)
        local del = UI:CreateButton(holder, L["Delete"], 90, 24)
        UI:SetButtonVariant(del, "danger")
        del:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
        -- An older copy of this guild (#394, #460): merged into the one in use, never deleted before that.
        local merge = UI:CreateButton(holder, L["Merge"], 90, 24)
        merge:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
        local inUse = UI:CreateText(holder, L["In use"], 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
        inUse:SetJustifyH("RIGHT")
        label:SetPoint("RIGHT", del, "LEFT", -8, 0)
        del:SetScript("OnClick", function()
            local e = dbList[i]
            if e and not e.current and not e.protected then
                GuildOS:AskDeleteGuildDB(e.key, function() F:Refresh() end)
            end
        end)
        merge:SetScript("OnClick", function()
            local e = dbList[i]
            if e and e.copy and not e.merged then GuildOS:AskMergeGuildDB(e.key) end
        end)
        F:Sync(function()
            local e = dbList[i]
            if not e then return end
            local when
            if not e.opened then when = L["never"]
            elseif e.est then when = string.format(L["before %s"], GuildOS:DateText(e.opened, "/%Y"))
            else when = GuildOS:DateText(e.opened, "/%Y") end
            label:SetText(string.format(L["%s · %s · last opened %s"], GuildOS:GuildDBLabel(e), sizeText(e.bytes), when))
            -- The one in use, and this guild's under another realm's key (#394), are never offered for deletion:
            -- the latter is an older copy, with Merge; once merged it says so, and only then is it deletable.
            local kept = e.current or e.protected
            local canMerge = (e.copy and not e.merged) and true or false
            del:SetShown(not kept)
            merge:SetShown(canMerge)
            inUse:ClearAllPoints()
            if canMerge then
                inUse:SetPoint("RIGHT", merge, "LEFT", -8, 0)
            elseif not kept then
                inUse:SetPoint("RIGHT", del, "LEFT", -8, 0)
            else
                inUse:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
            end
            inUse:SetText(e.current and L["In use"] or e.merged and L["Merged, safe to delete"]
                or e.copy and L["Older copy of this guild"] or L["This guild"])
            inUse:SetShown((kept or e.merged) and true or false)
            label:ClearAllPoints()
            label:SetPoint("LEFT", 0, 0)
            label:SetPoint("RIGHT", (kept or e.merged) and inUse or del, "LEFT", -8, 0)
        end)
        F:Row(holder, { h = 26, wide = true, gap = 4, shown = function() return dbList[i] ~= nil end })
    end
    F:Note(L["More guilds than shown: delete some and the rest appear here."], { gap = 4,
        shown = function() return #dbList > GUILD_DB_ROWS end })

    -- What /gos scan, errors, selftest, probe, probe chat and style preview do (#142).
    F:Section(L["Diagnostics"])
    F:Buttons({
        { L["Collect my data"], function() GuildOS:CollectMyDataNow() end },
        { L["View Errors"], function() GuildOS:ShowErrors() end },
        { L["Self-test"], function() if GuildOS.SelfTest then GuildOS.SelfTest:Run() end end },
        { L["Probe the client"], function() if GuildOS.Probe then GuildOS.Probe:Run() end end },
        { L["Probe chat"], function()
            -- It posts two lines in guild chat: asked first.
            GuildOS.Dialogs["GUILDOS_PROBE_CHAT"] = GuildOS.Dialogs["GUILDOS_PROBE_CHAT"] or {
                text = L["Post two test lines in guild chat?"],
                button1 = L["Probe chat"], button2 = L["Cancel"],
                OnAccept = function() if GuildOS.Probe then GuildOS.Probe:RunChat() end end,
                timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
            }
            GuildOS:ShowDialog("GUILDOS_PROBE_CHAT")
        end },
        -- What needs a key press on this client (#449): no dialog, nobody is invited or whispered.
        { L["Probe invites"], function() if GuildOS.Probe then GuildOS.Probe:RunInvite() end end },
        { L["Style preview"], function() if GuildOS.Style then GuildOS.Style:ShowPreview() end end },
    })
    F:Note(L["The results go to the chat window."], { gap = 6 })
    F:Check(L["Debug logging"], L["Until the next reload."],
        function() return GuildOS.Logger and GuildOS.Logger.debug end,
        function(checked)
            if GuildOS.Logger then GuildOS.Logger.debug = checked end
        end, { gap = 12 })

    if isOfficer then
        F:Section(L["Test functions"])
        F:Note(L["Simulate features to preview how they work. No data is sent to raid or guild chat."], { gap = 6 })
        -- Consumable Check: TBC content, only where the checker exists (ADR-0014).
        if GuildOS.ConsumableChecker then
            F:Action(L["Test Consumable Check"], L["Scans your current raid for missing consumables"], function()
                local results = GuildOS.ConsumableChecker:CheckRaid()
                if results then
                    local missing = GuildOS.ConsumableChecker:GetMissingCount(results)
                    GuildOS:Print(L["Consumable Check Test: "] .. missing .. L[" players missing buffs."])
                    GuildOS:Print(L["Use |cffFFD700/guildos consreport|r to see details in raid chat."])
                else
                    GuildOS:Print(L["Consumable check returned no results (not in a raid?)."])
                end
            end)
        end
        -- The Loot Master's tests: only where it exists, never on retail (ADR-0026).
        local LM = GuildOS.LootMaster
        if LM then
            -- A real roll in progress is never overwritten by a test (audit R20).
            local function rollOpen()
                if not LM:RollOpen() then return false end
                GuildOS:Print(L["|cffFFAA00A roll is open: the loot tests wait until it ends.|r"])
                return true
            end
            F:Action(L["Test Roll Popup"], L["Shows the raider roll popup with a sample item"], function()
                if rollOpen() then return end
                LM.testMode = true
                LM:ShowRollPopup("|cffff8000|Hitem:32837::::::::70:::::|h[Warglaive of Azzinoth]|h|r", 15, 32837)
                GuildOS:Print(L["Test roll popup shown (15s timer). Try MS/OS/Pass buttons."])
            end)
            F:Action(L["Test Wishlist Council"], L["Shows the ML council result frame with sample data"], function()
                if rollOpen() then return end
                LM.testMode = true
                local link = "|cffff8000|Hitem:32837::::::::70:::::|h[Warglaive of Azzinoth]|h|r"
                local fakeWinner = { name = GuildOS.Compat.PlayerName(), class = select(2, UnitClass("player")), wishlistType = "wishlist", order = 1 }
                local fakeCandidates = {
                    fakeWinner,
                    { name = "TestPlayer", class = "WARRIOR", wishlistType = "wishlist", order = 2 },
                    { name = "AnotherOne", class = "MAGE", wishlistType = "wishlist", order = 3 },
                }
                LM.activeLoot = { link = link, slot = nil, itemId = 32837 }
                LM:ShowCouncilResultFrame(fakeWinner, link, nil, fakeCandidates)
                GuildOS:Print(L["Test council frame shown. Award button won't work (no loot slot)."])
            end)
            F:Action(L["Test Roll Tracker"], L["Shows the ML roll tracker with sample roll data"], function()
                if rollOpen() then return end
                LM.testMode = true
                LM.activeLoot = {
                    link = "|cffa335ee|Hitem:30110::::::::70:::::|h[Tsunami Talisman]|h|r",
                    slot = nil, itemId = 30110, startTime = GetServerTime(), endTime = GetServerTime() + 30,
                }
                LM.rolls = {
                    ["TestWarrior-Realm"] = { name = "TestWarrior", class = "WARRIOR", rollType = "MS", roll = 87, prioOrder = 1 },
                    ["TestMage-Realm"] = { name = "TestMage", class = "MAGE", rollType = "MS", roll = 54, wishlist = { order = 2 } },
                    ["TestPriest-Realm"] = { name = "TestPriest", class = "PRIEST", rollType = "OS", roll = 92 },
                    ["TestRogue-Realm"] = { name = "TestRogue", class = "ROGUE", rollType = "PASS", roll = 0 },
                }
                LM:ShowRollFrame()
                GuildOS:Print(L["Test roll tracker shown with sample rolls."])
            end)
            F:Action(L["Test Loot Frame"], L["Opens the ML loot frame with sample items"], function()
                if rollOpen() then return end
                LM.testMode = true
                LM:ShowLootFrame({
                    { slot = 1, link = "|cffa335ee|Hitem:30110::::::::70:::::|h[Tsunami Talisman]|h|r",   name = "Tsunami Talisman",    quality = 4 },
                    { slot = 2, link = "|cffff8000|Hitem:32837::::::::70:::::|h[Warglaive of Azzinoth]|h|r", name = "Warglaive of Azzinoth", quality = 5 },
                    { slot = 3, link = "|cffa335ee|Hitem:30019::::::::70:::::|h[Ring of Endless Coils]|h|r", name = "Ring of Endless Coils", quality = 4 },
                })
                GuildOS:Print(L["Test loot frame shown with 3 sample items."])
            end)
        end
        F:Action(L["Test Raid Status"], L["Shows current raid tracking status and session count"], function()
            local RT = GuildOS.RaidTracker
            if not RT then return GuildOS:Print(L["|cffFF4444Raid Tracker module is disabled.|r"]) end
            GuildOS:Print(string.format(L["Raid Tracker: %d sessions recorded. Currently %s."], RT:GetTotalSessions(),
                RT.trackingActive and "|cff00ff00" .. L["tracking"] .. "|r" or "|cffFF4444" .. L["not tracking"] .. "|r"))
            if RT.currentRaid then GuildOS:Print(L["Active raid: "] .. (RT.currentRaid.name or L["Unknown"])) end
        end)
        F:Action(L["Test Attendance Export"], L["Opens the attendance export window"], function()
            local RT = GuildOS.RaidTracker
            if not RT then return GuildOS:Print(L["|cffFF4444Raid Tracker module is disabled.|r"]) end
            local json, err = RT:ExportForTMB()
            if json then
                GuildOS:ShowExportPopup(L["Attendance Export"], json)
            else
                GuildOS:Print(L["|cffFF4444Export failed:|r "] .. (err or L["No attendance data"]))
            end
        end)
    end

    F:Section(L["About"])
    local ver = UI:CreateText(F.content, "GuildOS v" .. (GuildOS.VERSION or "?"), 12, C.text.r, C.text.g, C.text.b)
    F:Row(ver, { h = 16 })
    F:Note(L["Made with care by "] .. "Chehul")
    -- Retail has no attunements (ADR-0026, issue #177); its wishlist came with issue #185.
    F:Note(GuildOS.Client.isRetail
        and L["GuildOS syncs your gear, professions, spec and wishlist with guildmates running the addon. Officer notes and trials stay officer-only."]
        or L["GuildOS syncs your gear, professions, attunements, spec and wishlist with guildmates running the addon. Officer notes and trials stay officer-only."],
        { gap = 8 })
    F:Note(L["Type /gos help to see every command."], { gap = 8 })
    F:Buttons({ { L["Links"], function()
        GuildOS:ShowExportPopup(L["GuildOS Links"],
            -- The site first: it is the one link here that does something for the person reading it.
            "App:  https://guildos.me/?utm_source=addon\n"
            .. "GitHub:  https://github.com/danielcosta42/GuildOS\n"
            .. "CurseForge:  https://www.curseforge.com/projects/1549177\n"
            .. "Wago:  https://addons.wago.io/addons/rNkyABKa")
    end, w = 120 },
        -- The game's own guild window, which the window's footer linked to before the Salão's phase 3 (#449).
        { L["Blizzard"], function() if GuildOS.OpenBlizzardGuildUI then GuildOS:OpenBlizzardGuildUI() end end, w = 120 } },
        { gap = 10 })
    F:Note(L["Project page, bug reports and updates"], { gap = 6 })

    -- /gos reset, behind a confirmation: it cannot be undone. Last, and red.
    F:Section(L["Danger zone"])
    F:Buttons({ { L["Erase guild data"], function() GuildOS:AskEraseGuildData() end, w = 170, variant = "danger" } })
    F:Note(L["Removes every GuildOS record of this guild on this PC, then reloads."], { gap = 6 })
end

----------------------------------------------------------------------
-- Credits (#449): what a player wants to know about the addon, on one page. On the wood, the crest: the
-- logo in its ring, the name in Cinzel gold, what it is, the version and the game as pills. Then the cards:
-- who made it, where to find the community (each link with a Copy that opens it in a box to select), the
-- thanks, the licence (its full text a click away), what it is built with, and this copy's details for a
-- bug report.
----------------------------------------------------------------------
local LINKS = {
    { key = "discord", glyph = "D", label = "Discord",    url = "https://discord.gg/8XA6gmNjja",                  note = "Help, bugs and ideas" },
    { key = "site",    glyph = "G", label = "guildos.me", url = "https://guildos.me/?utm_source=addon",           note = "The companion site of your guild" },
    { key = "github",  glyph = "</>", label = "GitHub",   url = "https://github.com/danielcosta42/GuildOS",       note = "Source code and bug reports" },
    { key = "curse",   glyph = "C", label = "CurseForge", url = "https://www.curseforge.com/projects/1549177",    note = "Downloads and updates" },
    { key = "wago",    glyph = "W", label = "Wago",       url = "https://addons.wago.io/addons/rNkyABKa",         note = "Downloads and updates" },
}
-- The rest of the Chehul family on WoW: Forever: what each is for and
-- its CurseForge page. ProfessionHelper stays out until it runs on Forever.
local FAMILY = {
    { key = "lodestar", glyph = "L", label = "Lodestar",  url = "https://www.curseforge.com/wow/addons/lodestar",                               note = "Leveling guides with an arrow to the next quest" },
    { key = "party",    glyph = "P", label = "PartyLens", url = "https://www.curseforge.com/wow/addons/partylens-lfg-group-finder",             note = "Group radar: the LFG channel and listings in one panel" },
    { key = "warmth",   glyph = "W", label = "Warmth",    url = "https://www.curseforge.com/wow/addons/warmth-campfires-camps-for-wow-forever",  note = "Campfires on your map and who is around them" },
}
local MIT = "MIT License\n\nCopyright (c) 2026 danielcosta42\n\n"
    .. "Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated "
    .. "documentation files (the \"Software\"), to deal in the Software without restriction, including without limitation "
    .. "the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to "
    .. "permit persons to whom the Software is furnished to do so, subject to the following conditions:\n\n"
    .. "The above copyright notice and this permission notice shall be included in all copies or substantial portions of "
    .. "the Software.\n\n"
    .. "THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO "
    .. "THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE "
    .. "AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, "
    .. "TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE "
    .. "SOFTWARE."
local BUILT_WITH = {
    { "Ace3: AceComm-3.0, CallbackHandler-1.0", "BSD" },
    { "LibStub", "Public domain" },
    { "ChatThrottleLib", "Public domain" },
    { "LibDeflate", "zlib" },
    { "Lib" .. "Serialize (its own copy)", "MIT" },
    { "Cinzel, Alegreya, Alegreya Sans", "SIL Open Font License" },
}

-- The help hub (UI/HelpPanel.lua), on this page's form.
PAGES.help = function(F, isOfficer)
    if UI.HelpPanel then UI.HelpPanel:Build(F, isOfficer) end
end

-- Live usage and the biggest spikes (UI/PerfPanel.lua), on this page's form.
PAGES.performance = function(F)
    if UI.PerfPanel then UI.PerfPanel:Build(F) end
end

local function gameName()
    local c = GuildOS.Client or {}
    if c.isAnniversary then return L["TBC Anniversary"] end
    if c.isRetail then return L["Retail"] end
    return L["WoW: Forever"]
end

local function details()
    local c = GuildOS.Client or {}
    return table.concat({
        "GuildOS v" .. tostring(GuildOS.VERSION or "?"),
        L["Game"] .. ": " .. gameName() .. " " .. tostring(c.version or "") .. " (" .. tostring(c.build or "") .. ", " .. tostring(c.interface or "") .. ")",
        L["Language"] .. ": " .. tostring(GetLocale and GetLocale() or "?"),
    }, "\n")
end

UI.CopyDetails = details   -- this copy's version, game and language, for the performance report too

-- A pill on the wood: a soft gold outline round a short text.
local function pill(parent, text)
    local p = CreateFrame("Frame", nil, parent)
    p:SetHeight(20)
    local fill = GuildOS.Style:Nine(p, "pill-line", 10, "BACKGROUND", 1)
    fill:SetColor(WOOD.gold2)
    p.text = UI:CreateText(p, text, 11, WOOD.gold2.r, WOOD.gold2.g, WOOD.gold2.b)
    p.text:SetPoint("CENTER", 0, 0)
    -- Measured again at each layout (a font not loaded yet measures short, #449 "WoW: Forever" spilled out);
    -- never under the label's length at the caption size, so a short measure cannot cut it.
    function p:Fit()
        local measured = math.ceil(tonumber(UI:TextWidth(self.text, 40)) or 40)
        local floor = math.ceil(#(self.text:GetText() or "") * 6.2)
        self:SetWidth(math.max(measured, floor) + 30)
    end
    p:Fit()
    return p
end

-- One line of the community card: a round glyph, the name and what it is for, the address, Copy.
local function linkRow(F, link)
    local row = CreateFrame("Frame", nil, F.content)
    row:SetSize(1, 40)
    local g = UI:CreateGlyph(row, 30)
    g:SetPoint("LEFT", 0, 0)
    g:Set(link.glyph, C.paperTitle)
    local name = UI:CreateText(row, link.label, 13, C.text.r, C.text.g, C.text.b)
    GuildOS:ApplyFont(name, 13, "button")
    name:SetPoint("TOPLEFT", g, "TOPRIGHT", 10, 1)
    local note = UI:CreateText(row, L[link.note], 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    note:SetPoint("LEFT", name, "RIGHT", 8, 0)
    note:SetWordWrap(false)
    note:SetJustifyH("LEFT")
    local url = UI:CreateText(row, link.url, 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    url:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
    url:SetWordWrap(false)
    url:SetJustifyH("LEFT")
    local copy = UI:SetButtonVariant(UI:CreateButton(row, L["Copy"], 70, 24), "ghost")
    copy:SetPoint("RIGHT", 0, 0)
    copy:SetScript("OnClick", function() GuildOS:ShowExportPopup(link.label, link.url) end)
    UI:AddTooltip(copy, link.label, { link.url, L["Opens the address in a box: Ctrl+C copies it."] })
    row.copy, row.url, row.note = copy, url, note
    F:Row(row, { gap = 6, wide = true, place = function(r, w)
        r:SetWidth(math.max(1, w))
        local room = math.max(40, w - 30 - 10 - copy:GetWidth() - 8)
        url:SetWidth(room)
        note:SetWidth(math.max(1, room - UI:TextWidth(name, 60) - 8))
        return 40
    end })
    return row
end

PAGES.credits = function(F)
    -- The crest, on the wood.
    local hero = CreateFrame("Frame", nil, F.content)
    hero:SetSize(1, 96)
    local glow = hero:CreateTexture(nil, "BACKGROUND")
    glow:SetTexture(GuildOS.Style.ART and GuildOS.Style.ART.halo or MEDIA .. "Salao\\halo")
    glow:SetSize(120, 120)
    glow:SetPoint("LEFT", -18, 0)
    glow:SetVertexColor(WOOD.gold2.r, WOOD.gold2.g, WOOD.gold2.b, 0.35)
    local logo = hero:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(MEDIA .. "minimap-logo")
    logo:SetSize(72, 72)
    logo:SetPoint("LEFT", 6, 0)
    local ring = hero:CreateTexture(nil, "OVERLAY")
    ring:SetTexture(GuildOS.Style.ART and GuildOS.Style.ART.ring or MEDIA .. "Salao\\ring")
    ring:SetSize(84, 84)
    ring:SetPoint("CENTER", logo, "CENTER", 0, 0)
    ring:SetVertexColor(WOOD.gold2.r, WOOD.gold2.g, WOOD.gold2.b, 1)
    local title = UI:CreateText(hero, "GuildOS", 28, WOOD.gold.r, WOOD.gold.g, WOOD.gold.b)
    GuildOS:ApplyFont(title, 28, "windowTitle")
    title:SetTextColor(WOOD.gold.r, WOOD.gold.g, WOOD.gold.b)
    title:SetPoint("TOPLEFT", logo, "TOPRIGHT", 20, 2)
    local tag = UI:CreateText(hero, L["The guild manager for WoW: Forever, TBC Anniversary and Retail."], 12,
        WOOD.textSoft.r, WOOD.textSoft.g, WOOD.textSoft.b)
    tag:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 1, -4)
    tag:SetJustifyH("LEFT")
    local pills = { pill(hero, "v" .. tostring(GuildOS.VERSION or "?")), pill(hero, gameName()), pill(hero, "MIT") }
    local function placePills()
        local x = 0
        for _, p in ipairs(pills) do
            p:Fit()
            p:ClearAllPoints()
            p:SetPoint("TOPLEFT", tag, "BOTTOMLEFT", x, -8)
            x = x + p:GetWidth() + 6
        end
    end
    placePills()
    F:Row(hero, { gap = 4, wide = true, place = function(h, w)
        placePills()
        h:SetWidth(math.max(1, w))
        tag:SetWidth(math.max(1, w - 72 - 26))
        return math.max(96, 2 + 32 + 4 + math.ceil(tag:GetStringHeight() or 14) + 8 + 20 + 6)
    end })
    F.hero = hero

    -- Who made it.
    F:Section(L["Made by"])
    local who = CreateFrame("Frame", nil, F.content)
    who:SetSize(1, 52)
    local av = UI:CreateGlyph(who, 44)
    av:SetPoint("LEFT", 0, 0)
    av:Set("C", C.paperTitle)
    local nm = UI:CreateText(who, "Chehul", 16, C.text.r, C.text.g, C.text.b)
    GuildOS:ApplyFont(nm, 16, "sectionTitle")
    nm:SetPoint("TOPLEFT", av, "TOPRIGHT", 12, -4)
    local handle = UI:CreateText(who, "danielcosta42", 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    handle:SetPoint("LEFT", nm, "RIGHT", 8, -1)
    local role = UI:CreateText(who, L["Creator and developer"], 12, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    role:SetPoint("TOPLEFT", nm, "BOTTOMLEFT", 0, -4)
    F:Row(who, { gap = 4, wide = true, h = 52 })
    F:Note(L["Made with care for the guilds that play together, in every client the addon runs on."], { gap = 8 })

    -- Where to find the community.
    F:Section(L["Community and links"])
    for _, link in ipairs(LINKS) do linkRow(F, link) end

    -- The rest of the family.
    F:Section(L["The Chehul family"])
    F:Note(L["GuildOS has siblings, made by the same hands and talking over the same hidden network."], { gap = 2 })
    for _, link in ipairs(FAMILY) do linkRow(F, link) end

    -- The thanks.
    F:Section(L["Thanks"])
    F:Note(L["To the supporters on Discord, whose ideas and screenshots shaped this redesign, and to every guild that tested GuildOS in its raids and its chat."])
    F:Note(L["Found a bug or have an idea? The Discord is the quickest way to reach us."], { gap = 8 })
    F:Buttons({ { L["Join the Discord"], function() GuildOS:ShowExportPopup("Discord", LINKS[1].url) end, w = 160, variant = "primary" } },
        { gap = 10 })

    -- The licence.
    F:Section(L["License"])
    F:Value(L["License"], function() return "MIT" end)
    F:Value(L["Copyright"], function() return "2026 danielcosta42" end)
    F:Note(L["Free to use, change and share, with the copyright notice kept. It comes with no warranty."], { gap = 8 })
    F:Buttons({ { L["Read the license"], function() GuildOS:ShowExportPopup(L["License"], MIT) end, w = 160 } }, { gap = 10 })

    -- What it is built with.
    F:Section(L["Built with"])
    for _, lib in ipairs(BUILT_WITH) do F:Value(lib[1], function() return lib[2] end) end
    F:Note(L["Thanks to their authors: each keeps its own license."], { gap = 8 })

    -- This copy, for a bug report.
    F:Section(L["This copy"])
    F:Value(L["Version"], function() return "v" .. tostring(GuildOS.VERSION or "?") end)
    F:Value(L["Game"], gameName)
    F:Value(L["Language"], function() return GetLocale and GetLocale() or "?" end)
    F:Buttons({ { L["Copy for a bug report"], function() GuildOS:ShowExportPopup(L["This copy"], details()) end, w = 190 } },
        { gap = 10 })
    F:Note(L["Type /gos help to see every command."], { gap = 8 })
end

----------------------------------------------------------------------
-- Building a page into a frame. A page is rebuilt only when what it shows
-- changed shape (rank, the guild's ranks, a module's data appearing); the
-- values are re-read on every refresh.
----------------------------------------------------------------------
local builtPages = setmetatable({}, { __mode = "k" })   -- content -> { [shape] = { form, parts } }
local function shapeOf(key, isOfficer)
    local parts = { key, isOfficer and "officer" or "member" }
    if key == "rules" and GuildControlGetNumRanks then
        for i = 1, GuildControlGetNumRanks() or 0 do   -- a rank renamed is a new shape too
            parts[#parts + 1] = tostring(GuildControlGetRankName and GuildControlGetRankName(i) or i)
        end
    elseif key == "modules" then
        for _, def in ipairs(UI:AllFeatures(nil)) do parts[#parts + 1] = def.id end
    elseif key == "chat" then
        parts[#parts + 1] = (GuildOS.db.mentions and "mentions" or "") .. (GuildOS.db.lfgPrefs and "lfg" or "")
    elseif key == "help" then
        -- The tours and the guides differ for the Guild Master.
        parts[#parts + 1] = GuildOS.Onboarding and GuildOS.Onboarding.Role() or ""
    end
    return table.concat(parts, ":")
end

function GuildOS:RefreshSettingsPanel(content, key)
    key = OLD_KEYS[key] or key
    if not PAGES[key] then key = "profile" end
    boot = boot or { font = (GuildOS.Style and GuildOS.Style.gameFont) == true,
                     dark = (GuildOS.Style and GuildOS.Style.darkMode) == true,
                     skin = GuildOS.Style and GuildOS.Style:Current() or "salao", modules = {} }
    local isOfficer = GuildOS:IsOfficer()
    local shape = shapeOf(key, isOfficer)
    local F = content.__settingsForm
    if not F or content.__settingsShape ~= shape then
        -- Each shape's page is built once and kept (memory audit): what a build made is set aside when the
        -- shape changes and shown again when it comes back, so an officer flag that flips at login, or two
        -- shapes taken in turn, no longer leave a whole page of frames behind on every change.
        local cache = builtPages[content]
        if not cache then cache = {}; builtPages[content] = cache end
        local old = content.__settingsShape and cache[content.__settingsShape]
        if old then
            for _, part in ipairs(old.parts) do part:Hide() end
        elseif F then
            for _, child in pairs({ content:GetChildren() }) do child:Hide() end
            for _, region in pairs({ content:GetRegions() }) do region:Hide() end
        end
        local kept = cache[shape]
        if kept then
            for _, part in ipairs(kept.parts) do part:Show() end
            F = kept.form
        else
            local before = {}
            for _, child in ipairs({ content:GetChildren() }) do before[child] = true end
            for _, region in ipairs({ content:GetRegions() }) do before[region] = true end
            F = newForm(content)
            PAGES[key](F, isOfficer)
            local parts = {}
            for _, child in ipairs({ content:GetChildren() }) do if not before[child] then parts[#parts + 1] = child end end
            for _, region in ipairs({ content:GetRegions() }) do if not before[region] then parts[#parts + 1] = region end end
            cache[shape] = { form = F, parts = parts }
        end
        content.__settingsForm, content.__settingsShape = F, shape
    end
    F:Refresh()
    return F
end

function GuildOS:CreateSettingsPanel(parent, _mainFrame)
    parent.subPanels = {}
    parent.activeSub = parent.activeSub or "profile"

    -- Anchored on the left only: UI:FlowBar reads GetWidth to wrap (as the Guild hub).
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetPoint("TOPLEFT", 10, -8)
    bar:SetSize(400, TAB_H)
    UI:StyleSubTabBar(bar)

    strip = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    strip:SetPoint("BOTTOMLEFT", 10, 8)
    strip:SetPoint("BOTTOMRIGHT", -12, 8)
    strip:SetHeight(STRIP_H)
    strip:SetBackdrop({ bgFile = WHITE8, edgeFile = WHITE8, edgeSize = GuildOS.UI:Edge(strip) })
    rule(strip)
    strip:SetBackdropColor(WOOD.panel.r, WOOD.panel.g, WOOD.panel.b, 1)
    strip:SetBackdropBorderColor(WOOD.line.r, WOOD.line.g, WOOD.line.b, 1)
    strip.text = UI:CreateText(strip, "", 12, WOOD.text.r, WOOD.text.g, WOOD.text.b)
    strip.text:SetPoint("LEFT", 12, 0)
    local reload = UI:SetButtonVariant(UI:CreateButton(strip, L["Reload"], 120, 24), "primary")
    reload:SetPoint("RIGHT", -5, 0)
    reload:SetScript("OnClick", function() ReloadUI() end)
    strip.text:SetPoint("RIGHT", reload, "LEFT", -12, 0)
    strip.text:SetJustifyH("LEFT")
    strip:Hide()

    local tabs, tabList = {}, {}
    local function anchorScroll(info, stripShown)
        info.scroll:ClearAllPoints()
        if parent.PlaceUnderSubBar then
            parent.PlaceUnderSubBar(info.scroll)
        else
            info.scroll:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 2, -10)
        end
        info.scroll:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -12, stripShown and (STRIP_H + 16) or 10)
    end
    strip.onToggle = function(shown)
        for _, info in pairs(parent.subPanels) do anchorScroll(info, shown) end
    end

    local function selectSub(key)
        key = OLD_KEYS[key] or key
        if not parent.subPanels[key] then key = "profile" end
        parent.activeSub = key
        for k, info in pairs(parent.subPanels) do info.scroll:SetShown(k == key) end
        for k, t in pairs(tabs) do t:SetActive(k == key) end
        local info = parent.subPanels[key]
        GuildOS:SafeCall(function()
            info.form = GuildOS:RefreshSettingsPanel(info.content, key)
        end)
        if key == "help" and UI.HelpPanel then UI.HelpPanel:Opened() end
    end
    parent.SelectSub = selectSub   -- deep links: /gos open settings <page>
    -- The Settings button's entries open these pages themselves (#445).
    UI:CollapsibleSubBar(parent, bar, function()
        local t = {}
        for key, info in pairs(parent.subPanels) do t[key] = info.scroll end
        return t
    end, { 2, -10 })

    for _, s in ipairs(SUBS) do
        local t = UI:CreateTab(bar, s.label, TAB_MIN, true)
        t:SetWidth(math.max(TAB_MIN, math.ceil(t.label:GetStringWidth()) + TAB_PAD))
        t:SetScript("OnClick", function() selectSub(s.key) end)
        tabs[s.key] = t
        tabList[#tabList + 1] = t
        local scroll, content = UI:CreateScrollFrame(parent, "GuildOSSettings_" .. s.key)
        -- Every part of a page sits on its sections' parchment cards: the controls take the paper's look.
        if Kit then content.__paper = true end
        local info = { scroll = scroll, content = content }
        anchorScroll(info, false)
        UI:BindScrollChildWidth(scroll, content, 20)
        scroll:Hide()
        parent.subPanels[s.key] = info
    end
    UI:FlowBar(bar, tabList, { gap = 4, rowGap = 4, rowH = TAB_H })

    parent:SetScript("OnShow", function() selectSub(parent.activeSub) end)
    UI:MakeResponsive(parent, function(_, w)
        bar:SetWidth(math.max(TAB_MIN, w - 20))
        UI:FlowBar(bar, tabList, { gap = 4, rowGap = 4, rowH = TAB_H })
        local info = parent.subPanels[parent.activeSub]
        if info and info.form then info.form:Layout(info.content:GetWidth()) end
    end)
    updateStrip()
end
