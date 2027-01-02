----------------------------------------------------------------------
-- Guild OS - Alliance panel (specs/salao/alianca.md §3.5)
-- Two screens, each a room's entry (UI/Rooms.lua):
--   * hall, the Salão's Alliance: the alliance's name and its guilds as far as the code and the
--     channel tell, who of them is on now (a best effort, and it says so), the raids open to the
--     alliance (guildos.me's, Alliance:OpenRaids), and the alliance room with the shared /g's switch;
--   * setup, the Officers' Room's Alliance: "From guildos.me" with the alliance's name while the site's
--     code is in force (managed there: nothing to paste), else the alliance code pasted by hand, which
--     gives the chat only; the guilds blocked on this account; and the alliance's bans (guildos.me's,
--     BanList), shown only while there is an alliance.
-- The ambassador pact's Manage tab, its bulletin and its overview are gone (§3.4).
--
-- Rule 10: no business logic here. Everything is read from Alliance, AllianceLink, AllianceChat and
-- BanList; actions call their methods.
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local UI = GuildOS.UI
local C  = GuildOS.Colors
local L  = GuildOS.L

local TAB_MIN_W = 80    -- narrowest a sub-tab may be drawn
local TAB_PAD = 20      -- label padding inside a sub-tab
local MAX_ONLINE = 24   -- names listed under "Online now"
local MAX_RAIDS = 5     -- open raids listed
local BAN_ROW_H = 18

-- Wrapped hint texts whose width has to follow the panel. Collected per CreateAlliancePanel call.
local flexHints = nil
local function addFlexHint(fs)
    if flexHints then flexHints[#flexHints + 1] = fs end
end

local function ALLY() return GuildOS.Alliance end

-- Explicit Show/Hide: these groups mix Frames, FontStrings and Textures.
local function setShown(widget, cond)
    if cond then widget:Show() else widget:Hide() end
end

-- The shared field (#371).
local function makeInput(parent, width, opts)
    return UI:CreateInput(parent, width, 24, opts)
end

-- A colour token as the hex an inline |c code takes (#371).
local function hex(c)
    return string.format("%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255)
end

-- A scroll frame filling `holder` and reaching UI.SCROLL_GUTTER past its right edge (#371).
local function fillScroll(scroll, content)
    scroll:SetPoint("TOPLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", UI.SCROLL_GUTTER, 0)
    UI:BindScrollChildWidth(scroll, content)
end

-- What this guild sends and receives of the alliance (the leader's switches on guildos.me, site spec 123), as two
-- lines for the officers: read from AllianceLink:ShareLists, nil while there is no alliance.
local SHARE_LABEL = {
    chat = L["the shared /g"], room = L["the alliance room"], raids = L["open raids"], directory = L["the directory"],
    crafters = L["crafters"], bans = L["bans"], map = L["positions on the map"],
}
local function shareText(link)
    if not (link and link.ShareLists and link:Pact()) then return nil end
    local sends, recvs = link:ShareLists()
    local function names(list)
        if #list == 0 then return L["nothing"] end
        local out = {}
        for i, item in ipairs(list) do out[i] = SHARE_LABEL[item] or item end
        return table.concat(out, ", ")
    end
    return string.format(L["This guild sends: %s."], names(sends)) .. "\n"
        .. string.format(L["This guild receives: %s."], names(recvs))
end

local function wrapText(parent, size, col)
    local fs = UI:CreateText(parent, "", size, col.r, col.g, col.b)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(true)
    fs:SetWidth(540)   -- until the panel's size is known (MakeResponsive)
    return fs
end

----------------------------------------------------------------------
-- The alliance room: the feed, the composer and the player's switches.
----------------------------------------------------------------------
local function BuildChat(panel)
    local CHAT = function() return GuildOS.AllianceChat end

    -- The status and the toggles share the screen's first line, flush with its edges (#371).
    local status = UI:CreateText(panel, "", UI.SP.META, C.textDim.r, C.textDim.g, C.textDim.b)
    status:SetPoint("LEFT", panel, "TOPLEFT", 0, -10)

    local sysBtn = UI:CreateButton(panel, L["Events"], 90, 20)
    sysBtn:SetPoint("TOPRIGHT", 0, 0)
    local clearBtn = UI:CreateButton(panel, L["Clear"], 70, 20)
    clearBtn:SetPoint("RIGHT", sysBtn, "LEFT", -6, 0)
    -- The shared /g: the allied guilds' /g in our guild chat (issue #344), each player's switch.
    local gchatBtn = UI:CreateButton(panel, L["Allied /g"], 120, 20)
    gchatBtn:SetPoint("RIGHT", clearBtn, "LEFT", -6, 0)
    if UI.AddTooltip then
        UI:AddTooltip(gchatBtn, L["Allied /g"], {
            L["Shows the allied guilds' /g in your guild chat, each line tagged with its guild."],
            L["Only on this account. Your own /g still reaches the allied guilds."],
        })
    end

    local holder = CreateFrame("Frame", nil, panel)
    holder:SetPoint("TOPLEFT", 0, -(20 + UI.GAP))
    holder:SetPoint("BOTTOMRIGHT", 0, 24 + UI.GAP)
    local scroll, content = UI:CreateScrollFrame(holder, "GuildOSAllianceChatScroll")
    fillScroll(scroll, content)

    local input = makeInput(panel, 100)
    input:SetPoint("BOTTOMLEFT", 0, 0)
    input:SetPoint("BOTTOMRIGHT", -(62 + UI.GAP), 0)
    local sendBtn = UI:CreateButton(panel, L["Send"], 62, 24)
    sendBtn:SetPoint("BOTTOMRIGHT", 0, 0)

    local empty = UI:CreateText(content, L["Nothing here yet. Say hello."], 11,
        C.textSoft.r, C.textSoft.g, C.textSoft.b)
    empty:Hide()

    -- Blocks are POOLED. Refresh runs on every incoming message and WoW never
    -- frees a frame, so building widgets per refresh leaked for the whole
    -- session. Created on demand, parked when the log shrinks.
    local blocks = {}
    -- Declared BEFORE getBlock: the hide button closes over it, and a later
    -- declaration would leave that closure pointing at a nil global.
    local refresh

    local function getBlock(i)
        if blocks[i] then return blocks[i] end

        local card = CreateFrame("Frame", nil, content, "BackdropTemplate")
        card:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = GuildOS.UI:Edge(card),
        })

        -- Left accent bar in the speaker's class colour. This is the "bubble":
        -- WHITE8x8 cannot round a corner without shipping an art asset, so the
        -- card reads as a card through the bar and the hairline border instead.
        local accent = card:CreateTexture(nil, "ARTWORK")
        accent:SetPoint("TOPLEFT", 0, 0)
        accent:SetPoint("BOTTOMLEFT", 0, 0)
        accent:SetWidth(3)

        -- The mockup's chat line (.chat .ln): a small round avatar in the speaker's class, the name and the time
        -- beside it, the lines under it; the guild's colour on a thin rail at the left.
        local icon = UI:CreateAvatar(card, 22, false)
        icon:SetPoint("TOPLEFT", 8, -4)
        icon:EnableMouse(false)

        local nameFS = UI:CreateText(card, "", 13, C.text.r, C.text.g, C.text.b)
        nameFS:SetPoint("TOPLEFT", 38, -5)
        nameFS:SetJustifyH("LEFT")

        local timeFS = UI:CreateText(card, "", 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
        timeFS:SetPoint("TOPRIGHT", -24, -6)

        local bodyFS = UI:CreateText(card, "", 13, C.text.r, C.text.g, C.text.b)
        bodyFS:SetPoint("TOPLEFT", 38, -22)
        bodyFS:SetJustifyH("LEFT")
        bodyFS:SetWordWrap(true)

        -- Only the icon and the name start a whisper: clicking the message text
        -- itself would fire every time somebody tries to select text.
        local hit = CreateFrame("Button", nil, card)
        hit:SetPoint("TOPLEFT", 8, -5)
        hit:SetSize(200, 22)
        -- Hovered, the name lights to `text` (#371): gold marks selection, not a link.
        hit:SetScript("OnEnter", function(self)
            if self.name then
                nameFS:SetTextColor(C.text.r, C.text.g, C.text.b)
            end
        end)
        hit:SetScript("OnLeave", function()
            local col = blocks[i] and blocks[i].nameColor
            if col then nameFS:SetTextColor(col[1], col[2], col[3]) end
        end)
        hit:SetScript("OnClick", function(self)
            -- WoW: Forever's "First Surname" is whispered as "First-Surname" (WhisperTarget).
            if self.name and ChatFrame_SendTell then ChatFrame_SendTell(GuildOS:WhisperTarget(self.name)) end
        end)

        local hide = CreateFrame("Button", nil, card)
        hide:SetSize(16, 16)
        hide:SetPoint("TOPRIGHT", -4, -4)
        hide.fs = hide:CreateFontString(nil, "OVERLAY")
        GuildOS:ApplyFont(hide.fs, 12)
        hide.fs:SetPoint("CENTER")
        hide.fs:SetText("\195\151")
        hide.fs:SetTextColor(C.textDim.r, C.textDim.g, C.textDim.b)
        hide:SetScript("OnEnter", function(self)
            self.fs:SetTextColor(C.red.r, C.red.g, C.red.b)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(L["Hide from the alliance feed"])
            GameTooltip:AddLine(L["The message was already delivered; this only clears it from the GuildOS feed."],
                0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end)
        hide:SetScript("OnLeave", function(self)
            self.fs:SetTextColor(C.textDim.r, C.textDim.g, C.textDim.b)
            GameTooltip:Hide()
        end)
        hide:SetScript("OnClick", function(self)
            local ok, err = GuildOS.AllianceChat:HideMessage(self.who, self.text)
            if not ok and err then GuildOS:Print(err) end
            refresh()
        end)

        blocks[i] = {
            card = card, accent = accent, icon = icon,
            nameFS = nameFS, timeFS = timeFS, bodyFS = bodyFS, hit = hit,
            hide = hide,
        }
        return blocks[i]
    end

    -- refresh is declared above, next to the block pool.

    local function doSend()
        local chat = CHAT()
        if not chat then return end
        -- Enter and click are hardware events, which is what makes a channel
        -- send legal here at all (see Modules/RecruitmentSystem.lua).
        if chat:Send(input:GetText()) then
            input:SetText("")
        else
            GuildOS:Print(L["Not connected to the alliance channel."])
        end
        refresh()
    end
    sendBtn:SetScript("OnClick", doSend)
    input:SetScript("OnEnterPressed", doSend)

    clearBtn:SetScript("OnClick", function()
        if CHAT() then CHAT():Clear() end
        refresh()
    end)
    sysBtn:SetScript("OnClick", function()
        local p = CHAT() and CHAT():Prefs()
        if p then p.system = not p.system end
        refresh()
    end)
    gchatBtn:SetScript("OnClick", function()
        local chat = CHAT()
        if chat then chat:SetShown("alliance", chat:Route("alliance") == "off") end
        refresh()
    end)

    refresh = function()
        local chat = CHAT()
        if not chat then return end
        chat:MarkRead()
        -- The child's width is kept by BindScrollChildWidth (fillScroll), gutter included (#371).
        -- No clear() here: the rows are pooled, so this refresh shows exactly
        -- the ones it needs and parks the rest at the end.

        local prefs = chat:Prefs()
        sysBtn.label:SetText(prefs.system and L["Events: on"] or L["Events: off"])
        gchatBtn.label:SetText(chat:Route("alliance") ~= "off" and L["Allied /g: shown"] or L["Allied /g: hidden"])
        -- Where the room stands (#449): a refusal by the server is said with its fix, never as "connecting".
        local state, err = chat:State()
        status:SetText(state == "joined" and L["Connected to the alliance room."]
            or state == "failed" and ("|cff" .. hex(C.warn) .. GuildOS.AllianceLink.JoinErrorText(err) .. "|r")
            or state == "joining" and L["connecting..."]
            or L["not connected"])

        local rawLog = chat:Log()
        local hidden = chat:HiddenSet()
        local log = {}
        for _, e in ipairs(rawLog) do
            if e.sys or not hidden[GuildOS.AllianceChat.HiddenKey(e.n, e.m)] then
                log[#log + 1] = e
            end
        end
        local groups = GuildOS.AllianceChat.GroupLog(log, GuildOS.AllianceChat.GROUP_WINDOW)
        local canHide = GuildOS.Alliance and GuildOS.Alliance:CanAdminister()
        local myGuild = GuildOS.Alliance and GuildOS.Alliance:MyGuildName()
        -- The wrap width of a message: refresh runs only while the tab is shown, so the child's
        -- width is real; the cards themselves hang by both sides (#371).
        local width = math.max(content:GetWidth(), 200)
        local y = 0

        for i, g in ipairs(groups) do
            local b = getBlock(i)
            local stamp = g.t and date("%H:%M", g.t) or ""

            if g.sys then
                -- Events stand apart: no card, no speaker, a line in `label`, or `warn` for a warning.
                -- No marker in front of it (#371).
                local col = hex((g.sys == "warn") and C.warn or C.label)
                b.card:SetBackdropColor(0, 0, 0, 0)
                b.card:SetBackdropBorderColor(0, 0, 0, 0)
                b.accent:Hide()
                b.icon:Hide()
                b.nameFS:Hide()
                b.hit:Hide()
                b.hide:Hide()
                b.timeFS:SetText(stamp)
                b.bodyFS:SetPoint("TOPLEFT", 0, -4)
                b.bodyFS:SetWidth(width - 60)
                b.bodyFS:SetText(string.format("|cff%s%s|r", col, g.lines[1] or ""))
                local h = math.max(18, (b.bodyFS:GetStringHeight() or 12) + 8)
                b.card:ClearAllPoints()
                b.card:SetPoint("TOPLEFT", 0, -y)
                b.card:SetPoint("TOPRIGHT", 0, -y)
                b.card:SetHeight(h)
                b.card:Show()
                y = y + h + 2
            else
                local info = GuildOS.Alliance and GuildOS.Alliance:SpeakerInfo(g.name)
                local cr, cg, cb = GuildOS:GetClassColor(info and info.class)
                local own = (g.guild == myGuild)

                -- No box: the dark card is the room's; our own guild's lines sit a shade lighter.
                b.card:SetBackdropColor(1, 1, 1, own and 0.03 or 0)
                b.card:SetBackdropBorderColor(0, 0, 0, 0)
                -- The rail is the GUILD's colour, matching the bulletin, so one
                -- colour means one guild everywhere in this panel. Class still
                -- reads off the icon and the name, which is where you look for
                -- it anyway.
                local gr, gg, gb = GuildOS.Alliance.GuildColor(g.guild)
                b.accent:SetColorTexture(gr, gg, gb, 0.95)
                b.accent:Show()

                b.icon:SetMember(g.name, info and info.class and tostring(info.class):upper() or nil)
                b.icon:Show()

                -- The guild tag stays dim for our own guild: in an alliance
                -- channel the signal worth reading is WHICH ALLY is speaking.
                b.nameFS:SetText(string.format("%s  |cff%s[%s]|r",
                    g.name or "?", hex(own and C.labelDim or C.info), g.guild or "?"))
                b.nameFS:SetTextColor(cr, cg, cb)
                b.nameColor = { cr, cg, cb }
                b.nameFS:Show()

                b.timeFS:SetText(stamp)
                b.bodyFS:SetPoint("TOPLEFT", 38, -22)
                b.bodyFS:SetWidth(width - 46)
                b.bodyFS:SetText(table.concat(g.lines, "\n"))

                local h = math.max(34, (b.bodyFS:GetStringHeight() or 12) + 28)
                b.card:ClearAllPoints()
                b.card:SetPoint("TOPLEFT", 0, -y)
                b.card:SetPoint("TOPRIGHT", 0, -y)
                b.card:SetHeight(h)
                b.card:Show()

                b.hit.name = g.name
                b.hit:Show()

                -- Hides the whole block's text, which is what the officer
                -- clicked on: a run of lines from one speaker reads as one
                -- message and pulling half of it would look like a glitch.
                b.hide.who = g.name
                b.hide.text = table.concat(g.lines, "\n")
                setShown(b.hide, canHide)
                y = y + h + 3
            end
        end

        -- Park every pooled block the log no longer needs.
        for i = #groups + 1, #blocks do
            blocks[i].card:Hide()
        end

        if #log == 0 then
            empty:SetPoint("TOPLEFT", 0, 0)
            empty:Show()
            y = 20
        else
            empty:Hide()
        end
        content:SetHeight(math.max(y, 1))
        -- Deferred one frame: the scroll range is recomputed after the content
        -- height lands, so scrolling to the bottom in this frame would clamp
        -- against the OLD range and leave the newest line off screen.
        local target = math.max(0, y - holder:GetHeight())
        GuildOS.Compat.After(0, function()
            if panel:IsVisible() then scroll:SetVerticalScroll(target) end
        end)
    end

    -- Repainted by the hall (BuildHall), which listens to the room for both.
    return refresh
end

----------------------------------------------------------------------
-- Salão › Alliance, as the mockup's (#449 phase 3): dark cards on the wood, in two columns from 700px and one
-- under the other below. On the left the alliance (its name, its guilds in their colours, the raids open to it);
-- on the right who is on now, and the alliance room as tall as what is left of the screen.
----------------------------------------------------------------------
local HALL_TWO, HALL_SHARE, HALL_GUTTER = 700, 0.535, 12
local HALL_PAD, HALL_TOP = 14, 16
local ROOM_MIN = 240

local function BuildHall(panel)
    local info = UI:CreateCard(panel, "", { dark = true })
    local onlineCard = UI:CreateCard(panel, "", { dark = true })
    local roomCard = UI:CreateCard(panel, "", { dark = true })

    -- Each card's title, its own line in the title face (the soft gold on the dark card).
    local title = UI:CreateSectionTitle(info, "", true)
    local empty = wrapText(info, 12, C.textSoft)
    local guildsFS = wrapText(info, 12, C.text)
    local shareFS = wrapText(info, 11, C.textSoft)
    local raidsHdr = UI:CreateSectionTitle(info, L["Open raids"], true)
    local raidsFS = wrapText(info, 12, C.text)
    local onlineHdr = UI:CreateSectionTitle(onlineCard, L["Online now"], true)
    local onlineFS = wrapText(onlineCard, 12, C.text)
    local onlineHint = wrapText(onlineCard, 11, C.textSoft)
    onlineHint:SetText(L["Best effort: only who spoke on the alliance channel or runs GuildOS is seen."])
    local roomHdr = UI:CreateSectionTitle(roomCard, L["Alliance room"], true)
    roomHdr:SetPoint("TOPLEFT", HALL_PAD, -HALL_TOP)
    -- What the room is, under its title (#449): not /g, and readable by every allied member.
    local roomHint = wrapText(roomCard, 11, C.textSoft)
    roomHint:SetText(L["A chat for every guild of the alliance, apart from /g. Every member of every allied guild can read it."])
    roomHint:SetPoint("TOPLEFT", HALL_PAD, -(HALL_TOP + 20))
    roomHint:SetPoint("RIGHT", roomCard, "RIGHT", -HALL_PAD, 0)

    -- The room fills its card under the title and its hint.
    local room = CreateFrame("Frame", nil, roomCard)
    room:SetPoint("TOPLEFT", HALL_PAD, -(HALL_TOP + 44))
    room:SetPoint("BOTTOMRIGHT", -HALL_PAD, HALL_PAD - 4)
    local refreshRoom = BuildChat(room)

    -- A line of text in a card, at `y` from its top, `w` wide; the next line's y.
    local function place(fs, y, w)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", HALL_PAD, -y)
        if w then fs:SetWidth(w) end
        fs:Show()
        return y + math.max(14, fs:GetStringHeight() or 12) + 6
    end
    local function put(card, x, y, w, h)
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", x, -y)
        card:SetSize(w, h)
        card:Show()
        return y + h + HALL_GUTTER
    end

    local function refresh()
        local ally = ALLY()
        local pact = ally and ally:Get()
        local inPact = pact ~= nil
        local W = math.max(260, (panel:GetWidth() or 0))
        local two = W >= HALL_TWO
        local lw = two and math.floor((W - HALL_GUTTER) * HALL_SHARE) or W
        local rw = two and (W - HALL_GUTTER - lw) or W
        for _, w in ipairs({ guildsFS, shareFS, raidsHdr, raidsFS, onlineCard, roomCard, room }) do
            w:Hide()
        end
        setShown(empty, not inPact)
        if not inPact then
            title:SetText(L["Alliance"])
            -- With the site's block read and naming none, guildos.me says so; with no block at all (a member without the
            -- companion), the code may still be on its way from an officer who runs it (#449).
            local link = GuildOS.AllianceLink
            local siteSays = link and link:SiteCode()
            local lines = { L["This guild is not in an alliance yet."],
                siteSays == nil and L["If the guild is in an alliance on guildos.me, the code arrives when an officer who runs the companion is online."]
                    or (ALLY() and ALLY().MOVED or "") }
            empty:SetText(table.concat(lines, "\n"))
            local y = place(title, HALL_TOP)
            y = place(empty, y + 2, lw - 2 * HALL_PAD)
            put(info, 0, 2, lw, y + HALL_PAD - 6)
            return
        end
        local name = ally:Name() or pact.tag
        GuildOS:SetTitleText(title, name == pact.tag and name or string.format("%s [%s]", name, pact.tag))
        local y = place(title, HALL_TOP)

        -- The guilds, in their colours, ours marked, the others with how many are seen on now.
        local parts = {}
        -- How many the site lists of each allied guild (GOSALLY1's directory), when it sent one.
        local counts = {}
        for _, d in ipairs(ally:Directory()) do counts[d.guild] = #d.members end
        for _, g in ipairs(ally:Guilds()) do
            local label = "|cff" .. ally.GuildColorHex(g.name) .. g.name .. "|r"
            if counts[g.name] and counts[g.name] > 0 then
                label = label .. " |cff" .. hex(C.textSoft) .. string.format(L["(%d in the directory)"], counts[g.name]) .. "|r"
            end
            if g.mine then
                label = label .. " " .. L["(you)"]
            elseif (g.online or 0) > 0 then
                label = label .. " |cff" .. hex(C.ok) .. string.format(L["%d online"], g.online) .. "|r"
            end
            parts[#parts + 1] = label
        end
        guildsFS:SetText(table.concat(parts, "\n"))
        y = place(guildsFS, y + 2, lw - 2 * HALL_PAD)
        -- What flows, as the leader set it on guildos.me (site spec 123).
        local shared = shareText(GuildOS.AllianceLink)
        if shared then
            shareFS:SetText(shared)
            y = place(shareFS, y + 2, lw - 2 * HALL_PAD)
        end

        -- Raids open to the alliance, from guildos.me (GOSALLY1): nothing until the site sends them.
        local raids = ally:OpenRaids()
        if #raids > 0 then
            local asOf = ally:AsOf()
            raidsHdr:SetText(L["Open raids"] .. (asOf and ("  |cff" .. hex(C.textSoft)
                .. string.format(L["(as of %s)"], GuildOS:LocalDate("%a %H:%M", asOf)) .. "|r") or ""))
            y = place(raidsHdr, y + 10)
            local lines = {}
            for i = 1, math.min(#raids, MAX_RAIDS) do
                local r = raids[i]
                local when = r.when and GuildOS:DateText(r.when, " %H:%M") or "?"
                local count = r.size and string.format(" (%d/%d)", r.going or 0, r.size)
                    or (r.going and string.format(" (%d)", r.going) or "")
                local extra = (r.where and ("  " .. GuildOS:SanitizeUserText(r.where, 80)) or "")
                    .. (r.leader and ("  " .. string.format(L["led by %s"], GuildOS:SanitizeUserText(r.leader, 48))) or "")
                lines[#lines + 1] = when .. "  " .. GuildOS:SanitizeUserText(r.title or "?", 60) .. count
                    .. "  |cff" .. ally.GuildColorHex(r.guild) .. "[" .. tostring(r.guild or "?") .. "]|r"
                    .. "|cff" .. hex(C.textSoft) .. extra .. "|r"
            end
            -- Nothing here signs anybody up (alianca.md §3.2): the site and Discord do.
            lines[#lines + 1] = "|cff" .. hex(C.textSoft) .. L["Sign up in Discord or on the website."] .. "|r"
            raidsFS:SetText(table.concat(lines, "\n"))
            y = place(raidsFS, y, lw - 2 * HALL_PAD)
        end
        local yl = put(info, 0, 2, lw, y + HALL_PAD - 6)

        -- Who of the alliance is on now, by guild.
        local online, names = ally:OnlineNow(), {}
        for i = 1, math.min(#online, MAX_ONLINE) do
            local p = online[i]
            names[#names + 1] = p.name .. " |cff" .. ally.GuildColorHex(p.guild) .. "[" .. p.guild .. "]|r"
        end
        if #online > MAX_ONLINE then names[#names + 1] = "+" .. (#online - MAX_ONLINE) end
        onlineFS:SetText(#names > 0 and table.concat(names, ", ") or L["nobody online"])
        local oy = place(onlineHdr, HALL_TOP)
        oy = place(onlineFS, oy + 2, rw - 2 * HALL_PAD)
        oy = place(onlineHint, oy, rw - 2 * HALL_PAD)
        local xr, yr = two and (lw + HALL_GUTTER) or 0, two and 2 or yl
        yr = put(onlineCard, xr, yr, rw, oy + HALL_PAD - 6)

        -- The alliance room, as tall as what is left under the cards on its side.
        local roomH = math.max(ROOM_MIN, (panel:GetHeight() or 0) - yr - 2)
        put(roomCard, xr, yr, rw, roomH)
        room:Show()
        refreshRoom()
    end

    if GuildOS.AllianceChat then
        GuildOS.AllianceChat:OnRefresh(function()
            if panel:IsVisible() then refresh() end
        end)
    end
    -- Laid out again at the screen's new width.
    if panel.HookScript then
        panel:HookScript("OnSizeChanged", function() if panel:IsVisible() then GuildOS:SafeCall(refresh) end end)
    end
    return refresh
end

----------------------------------------------------------------------
-- Officers' Room › Alliance
----------------------------------------------------------------------
-- The Officers' Room's Alliance is drawn on a parchment card (specs/salao/fase3.md): the paper's inks
-- (UI/Kit.lua), the shared colours where the kit is absent.
local P = setmetatable({}, { __index = function(_, k)
    local Kit = rawget(GuildOS, "Kit")
    return (Kit and Kit.PAPER or C)[k]
end })

local function BuildSetup(panel)
    local LINK = function() return GuildOS.AllianceLink end
    local board = UI:CreateBoard(panel, { name = "GuildOSAllianceSetupBoard" })
    local state = { officer = false, site = false, blocking = false, bans = false, share = false }

    -- The code (the mockup's "Alliance code"): where it stands, the tag and Generate, the code, and Save for
    -- the guild at the card's bottom right. Pasted by hand the code gives the chat only (alianca.md §3.3).
    local codeCard = board:Card(L["Alliance code"], { col = 1 })
    local status = UI:CreateText(codeCard, "", 12, P.text.r, P.text.g, P.text.b)
    status:SetJustifyH("LEFT")
    codeCard:Add(status, { place = function(fs, w) fs:SetWidth(w); return math.ceil(tonumber(fs:GetStringHeight()) or 14) end })
    local chatOnly = wrapText(codeCard, UI.SP.META, P.textSoft)
    chatOnly:SetText(L["Chat only: the shared /g and the alliance room. Members, crafters, raids and bans come from guildos.me."])
    codeCard:Add(chatOnly, { gap = 4, place = function(fs, w) fs:SetWidth(w); return math.ceil(tonumber(fs:GetStringHeight()) or 12) end })
    -- What this guild sends and receives (the leader's switches, site spec 123), while there is an alliance.
    local shareLine = wrapText(codeCard, UI.SP.META, P.textSoft)
    codeCard:Add(shareLine, { gap = 4, shown = function() return state.share end,
        place = function(fs, w) fs:SetWidth(w); return math.ceil(tonumber(fs:GetStringHeight()) or 12) end })
    local editing = function() return state.officer and not state.site end

    local tagBox = makeInput(codeCard, 110)
    local genBtn = UI:CreateButton(codeCard, L["Generate"], 110, 24)
    genBtn:SetWidth(math.ceil(tonumber(genBtn.label:GetStringWidth()) or 60) + 24)
    local tagField = codeCard:Field(L["Tag (letters and numbers)"], tagBox, { w = 160, button = genBtn, gap = 10, shown = editing })
    local lineBox = makeInput(codeCard, 300)
    lineBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    codeCard:Field(L["Alliance code"], lineBox, { shown = editing })
    local hint = wrapText(codeCard, UI.SP.META, P.textDim)
    hint:SetText(L["Paste this same code here in every guild of the alliance and save, once. It goes in the guild master's public note where the game allows it, and every member hands it on at login: nobody in particular has to be online."])
    codeCard:Add(hint, { shown = editing, place = function(fs, w) fs:SetWidth(w); return math.ceil(tonumber(fs:GetStringHeight()) or 12) end })
    local removeBtn = UI:CreateButton(codeCard, L["Turn off for the guild"], 170, 24)
    removeBtn:SetWidth(math.ceil(tonumber(removeBtn.label:GetStringWidth()) or 120) + 24)
    local writeBtn = UI:CreateButton(codeCard, L["Save for the guild"], 170, 24)
    UI:SetButtonVariant(writeBtn, "primary")
    writeBtn:SetWidth(math.ceil(tonumber(writeBtn.label:GetStringWidth()) or 120) + 24)
    codeCard:Actions({ removeBtn, writeBtn }, { shown = editing })
    local tagLbl = tagField.label

    -- An allied guild blocked on this account: its lines on the channel are not shown, and nobody is told.
    local blockCard = board:Card(L["Ignore a guild locally"], { col = 2, shown = function() return state.blocking end })
    local blockBox = makeInput(blockCard, 200)
    local blockBtn = UI:CreateButton(blockCard, L["Block"], 90, 24)
    blockCard:Field(L["Guild"], blockBox, { button = blockBtn })
    local blockedFS = wrapText(blockCard, UI.SP.META, P.textDim)
    blockCard:Add(blockedFS, { place = function(fs, w) fs:SetWidth(w); return math.ceil(tonumber(fs:GetStringHeight()) or 12) end })
    local unblockBtn = UI:CreateButton(blockCard, L["Unblock"], 90, 24)
    blockCard:Actions({ unblockBtn })

    -- The alliance's bans, guildos.me's (BanList, #408): read-only, an alert for the officers. Hidden while
    -- this guild has no alliance on the site (audit B7).
    local bansCard = board:Card(L["The alliance's bans"], { col = 2, fill = true, minH = 160,
        shown = function() return state.bans end })
    local bansHdr = bansCard
    local holder = bansCard:Body(BAN_ROW_H * 4)
    local scroll, content = UI:CreateScrollFrame(holder, "GuildOSAllianceBansScroll")
    fillScroll(scroll, content)
    local bansEmpty = wrapText(content, 11, P.textSoft)
    bansEmpty:SetPoint("TOPLEFT", 0, 0)
    bansEmpty:SetText(L["No bans from the alliance. The site sends them with the companion when other guilds share theirs."])
    addFlexHint(bansEmpty)
    local rows = {}
    local function row(i)
        if rows[i] then return rows[i] end
        local fs = UI:CreateText(content, "", 11, P.text.r, P.text.g, P.text.b)
        fs:SetPoint("TOPLEFT", 0, -(i - 1) * BAN_ROW_H)
        fs:SetPoint("RIGHT", content, "RIGHT", 0, 0)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        rows[i] = fs
        return fs
    end

    local refresh
    local function say(ok, err)
        if not ok and err then GuildOS:Print(err) end
    end

    genBtn:SetScript("OnClick", function()
        local link = LINK()
        if not link then return end
        local tag = GuildOS.Alliance.NormalizeTag(tagBox:GetText())
        if tag == "" then
            GuildOS:Print(L["Name the alliance with a tag."])
            return
        end
        -- The same tag keeps its key, so the guilds already set need nothing new.
        local cfg = link:Config()
        local key = (cfg and cfg.tag == tag) and cfg.key or link.NewKey()
        lineBox:SetText(link.Build(tag, key))
        lineBox:HighlightText()
    end)
    writeBtn:SetScript("OnClick", function()
        local link = LINK()
        if not link then return end
        local ok, err = link:SetCode(strtrim(lineBox:GetText() or ""))
        say(ok, err)
        -- `err` is true when it went in the guild master's note too (issue #431).
        if ok and err == true then
            GuildOS:Print(L["Saved in the guild master's public note. Every member gets it at login, with nobody online."])
        elseif ok then
            GuildOS:Print(L["Saved. The guild gets it now."])
        end
        refresh()
    end)
    removeBtn:SetScript("OnClick", function()
        local link = LINK()
        if not link then return end
        say(link:SetCode(nil))
        refresh()
    end)
    blockBtn:SetScript("OnClick", function()
        say(ALLY():Block(blockBox:GetText()))
        blockBox:SetText("")
        refresh()
    end)
    unblockBtn:SetScript("OnClick", function()
        say(ALLY():Unblock(blockBox:GetText()))
        blockBox:SetText("")
        refresh()
    end)

    local function refreshBans(officer)
        local BL = GuildOS.BanList
        local list = (officer and BL) and BL:AllianceBans() or nil
        local shown = officer and BL and ((list and #list > 0) or BL:HasSiteAlliance()) or false
        state.bans = shown and true or false
        setShown(bansHdr, shown)
        for _, fs in ipairs(rows) do fs:Hide() end
        if not shown then return end
        local n = 0
        for _, b in ipairs(list or {}) do
            n = n + 1
            local fs = row(n)
            fs:SetText(string.format("|cff%s%s|r  %s", hex(P.red), tostring(b.name or "?"), BL.AllianceLine(b))
                .. (b.note and ("  |cff" .. hex(P.textDim) .. b.note .. "|r") or ""))
            fs:Show()
        end
        setShown(bansEmpty, n == 0)
        content:SetHeight(math.max(1, n * BAN_ROW_H, n == 0 and 30 or 0))
    end

    refresh = function()
        local link = LINK()
        if not link then return end
        local cfg = link:Config()
        local mine = ALLY() and ALLY():MyGuildName()
        local pact = link:Pact()
        local site = cfg ~= nil and cfg.site == true
        chatOnly:SetText(site
            and L["This alliance is managed on guildos.me: its guilds, its key and who sees what. The companion brings it here; there is nothing to paste."]
            or L["Chat only: the shared /g and the alliance room. Members, crafters, raids and bans come from guildos.me."])
        if site then
            -- The site's code is in force (alianca.md §3.2): managed there, nothing to paste here.
            status:SetText(string.format(L["From guildos.me: %s [%s]"], cfg.name or cfg.tag, cfg.tag))
        elseif pact and cfg and cfg.open then
            local n = 0
            for _ in pairs(pact.guilds) do n = n + 1 end
            status:SetText(string.format(L["Active: %s, %d guilds."], cfg.tag, n))
        elseif cfg and mine and cfg.guilds[mine] then
            status:SetText(string.format(L["Active: %s, %d guilds."], cfg.tag, #cfg.order))
        elseif cfg then
            status:SetText(L["The code does not name this guild."])
        else
            status:SetText(L["No alliance set up for this guild."]
                .. (link:SiteCode() == nil and ("\n" .. L["If the guild is in an alliance on guildos.me, the code arrives when an officer who runs the companion is online."]) or ""))
        end
        -- The server refused the channel (#449): said here too, with its fix, since the code is set here.
        local chatState, chatErr
        if GuildOS.AllianceChat then chatState, chatErr = GuildOS.AllianceChat:State() end
        if chatState == "failed" and chatErr then
            status:SetText((status:GetText() or "") .. "\n|cff" .. hex(P.red) .. link.JoinErrorText(chatErr) .. "|r")
        end
        -- WoW: Forever: the hidden channel's background messages (the allies' map) are off until probed (#466).
        local off = cfg and link.ChannelOffNote and link.ChannelOffNote()
        if off then status:SetText((status:GetText() or "") .. "\n|cff" .. hex(P.textDim) .. off .. "|r") end
        local shared = shareText(link)
        state.share = shared ~= nil
        shareLine:SetText(shared or "")
        setShown(shareLine, shared ~= nil)
        local officer = GuildOS:IsOfficer()
        state.officer, state.site = officer and true or false, site and true or false
        for _, w in ipairs({ tagLbl, tagBox, genBtn, lineBox, writeBtn, removeBtn, hint }) do
            setShown(w, officer and not site)
        end
        local blocking = officer and pact ~= nil
        state.blocking = blocking and true or false
        setShown(blockCard, blocking)
        if blocking then
            local list = ALLY():Blocked()
            blockedFS:SetText(#list > 0 and string.format(L["Blocked: %s"], table.concat(list, ", "))
                or L["Lines from a blocked guild are not shown on this account. Nobody is told."])
        end
        refreshBans(officer)
        if board.Layout then board:Layout() end
        if not officer or site then return end
        if not lineBox:HasFocus() then
            local line = link:Suggest()
            local parsed = line and link.Parse(line)
            lineBox:SetText(line or "")
            if parsed and tagBox:GetText() == "" then
                tagBox:SetText(parsed.tag)
            end
        end
        if link:Config() then removeBtn:Enable() else removeBtn:Disable() end
    end
    return refresh
end

----------------------------------------------------------------------
-- Salão › Alliance › Manage (#617, specs/alianca-unificada): the open alliance managed from the game
----------------------------------------------------------------------
-- What the guild master asks goes to guildos.me on the companion's next upload (Modules/AllianceDesk.lua); the
-- screen says what waits and what the site refused (ui-ux-pro-max: state-clarity, persistent-errors). Every other
-- member sees the same cards read-only, with no button they cannot use (read-only-distinction). One primary action
-- per card (primary-action); leaving, removing and dissolving ask first in a danger dialog (confirmation-dialogs,
-- destructive-emphasis). The chats' routes are each player's, on this character (user-preferences).
local DESK_INVITES = 3     -- invites to this guild drawn at once
local DESK_SENT = 5        -- sent invites listed, each with its Cancel
local DESK_ROW_H = 22      -- a row of the share table
local COMPANION_URL = "https://guildos.me/download"

local function deskDialogs()
    local D = GuildOS.Dialogs
    if not D or D.GUILDOS_ALLY_LEAVE then return end
    local function ask(op, field)
        return function(self, data)
            data = data or (self and self.data)
            local Desk = GuildOS.AllianceDesk
            if not Desk or type(data) ~= "table" then return end
            local id, why = Desk:Ask(op, field and { guild = data.guild } or nil)
            if data.after then data.after(id, why) end
        end
    end
    D.GUILDOS_ALLY_LEAVE = {
        text = L["Leave %s? The alliance's chat and bans stop for your guild. Coming back takes a new invite."],
        button1 = L["Leave the alliance"], button2 = L["Stay"], danger = true,
        OnAccept = ask("leave"), timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    D.GUILDOS_ALLY_DISSOLVE = {
        text = L["Dissolve %s? Every guild leaves it and its chat stops."],
        button1 = L["Dissolve"], button2 = L["Cancel"], danger = true, irreversible = true,
        OnAccept = ask("dissolve"), timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    D.GUILDOS_ALLY_REMOVE = {
        text = L["Remove %s from the alliance? Its chat with you stops, and coming back takes a new invite."],
        button1 = L["Remove"], button2 = L["Cancel"], danger = true,
        OnAccept = ask("remove", true), timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
end

local function BuildDesk(panel, host)
    local Forms = GuildOS.Forms
    local DESK = function() return GuildOS.AllianceDesk end
    local CHAT = function() return GuildOS.AllianceChat end
    local board = UI:CreateBoard(panel, { name = "GuildOSAllianceDeskBoard" })
    -- form: the form open on the empty state ("create" or "code"); decide: this client may ask the site.
    local st = { form = nil, decide = false, mode = "none", family = false, site = nil, invites = {}, sent = {},
                 pending = {}, refusals = {}, companion = "on", waitJoin = nil, pasted = false, code = nil, familyMain = false }
    local refresh
    local shareSeen = {}   -- the switches drawn: the queued change over the site's
    local function textRow(card, size, ink, opts)
        opts = opts or {}
        local fs = UI:CreateText(card, "", size or UI.SP.META, (ink or P.text).r, (ink or P.text).g, (ink or P.text).b)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(true)
        card:Add(fs, { gap = opts.gap, shown = opts.shown, place = function(f, w)
            f:SetWidth(math.max(1, w))
            return math.ceil(tonumber(f:GetStringHeight()) or 14)
        end })
        return fs
    end
    local function said(line, id, why)
        if id then
            line:Ok(L["Waiting for the companion: it goes to guildos.me on the next upload (logout or /reload)."])
        else
            line:Fail(DESK().WhyText(why))
        end
        refresh()
    end
    local hasSite = function() return st.site ~= nil end
    local deciding = function() return st.decide end

    -- What waits for the companion, and the companion's state (the mock's section 2).
    local waitCard = board:Card(L["Waiting for the companion"], { span = true,
        shown = function() return #st.pending > 0 or (st.decide and st.companion ~= "on") end })
    local waitFS = textRow(waitCard, 12)
    local waitHint = textRow(waitCard, UI.SP.META, P.textSoft)
    -- Where the companion is, in a box that selects itself (the game opens no link): Ctrl+C copies it.
    local urlBox = makeInput(waitCard, 260)
    urlBox:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    urlBox:SetScript("OnMouseUp", function(self) self:SetFocus(); self:HighlightText() end)
    urlBox:SetScript("OnTextChanged", function(self, user) if user then self:SetText(COMPANION_URL); self:HighlightText() end end)
    waitCard:Field(L["Get the companion (Ctrl+C copies)"], urlBox, { shown = function() return st.companion == "none" end })

    -- What the site refused, in the red ink until dismissed (persistent-errors).
    local refusedCard = board:Card(L["Refused by guildos.me"], { span = true, shown = function() return #st.refusals > 0 end })
    local refusedFS = textRow(refusedCard, 12, P.red)
    local dismissBtn = Forms:Button(refusedCard, L["Dismiss"])
    refusedCard:Actions({ dismissBtn })

    -- State A: no alliance (empty-states: what it is, and the one way in).
    local aloneCard = board:Card(L["Alliance"], { col = 1,
        shown = function() return not hasSite() and st.form == nil and not st.family end })
    local aloneFS = textRow(aloneCard, 12)
    local aloneSoft = textRow(aloneCard, UI.SP.META, P.textSoft)
    local codeBtn = Forms:Button(aloneCard, L["I have a code"])
    local createBtn = Forms:Button(aloneCard, L["Create alliance"], "primary")
    aloneCard:Actions({ codeBtn, createBtn }, { shown = function() return st.decide and not st.waitJoin and not st.code end })

    -- Create: the name, the tag and what the alliance shares from the start (progressive-disclosure).
    local createCard = board:Card(L["Create alliance"], { col = 1, shown = function() return st.form == "create" end })
    local nameBox = makeInput(createCard, 220)
    local tagBox = makeInput(createCard, 90)
    createCard:Pair(Forms:MakeField(createCard, L["Name (2 to 48 characters)"], nameBox),
        Forms:MakeField(createCard, L["Tag (letters and numbers)"], tagBox), { split = 0.65 })
    createCard:Note(L["What the alliance shares (the leader changes it later):"], { gap = 8 })
    local startChecks = {}
    for _, item in ipairs({ "chat", "room", "raids", "bans", "crafters", "directory", "map" }) do
        local chk = createCard:Check(GuildOS.AllianceDesk and GuildOS.AllianceDesk.ITEM_LABEL[item] or item, nil, { gap = 2 })
        startChecks[item] = chk.checkbox or chk
    end
    local createLine = createCard:Status()
    local createCancel = Forms:Button(createCard, L["Cancel"])
    local createGo = Forms:Button(createCard, L["Create"], "primary")
    createCard:Actions({ createCancel, createGo })

    -- "I have a code": an open invite's code, from another guild's officer.
    local codeCard = board:Card(L["I have a code"], { col = 1, shown = function() return st.form == "code" end })
    local codeBox = makeInput(codeCard, 220)
    codeCard:Field(L["Invite code"], codeBox, { hint = L["The guild that invites you gives it on guildos.me or in the game."] })
    local codeLine = codeCard:Status()
    local codeCancel = Forms:Button(codeCard, L["Cancel"])
    local codeGo = Forms:Button(codeCard, L["Accept and join"], "primary")
    codeCard:Actions({ codeCancel, codeGo })

    -- State B: invites named for this guild.
    local inviteCards = {}
    for i = 1, DESK_INVITES do
        local c = board:Card(L["Invite to an alliance"], { col = 2,
            shown = function() return not hasSite() and st.invites[i] ~= nil and not st.waitJoin end })
        c.fs = textRow(c, 12)
        c.soft = textRow(c, UI.SP.META, P.textSoft)
        c.line = c:Status()
        c.decline = Forms:Button(c, L["Decline"])
        c.accept = Forms:Button(c, L["Accept and join"], "primary")
        c:Actions({ c.decline, c.accept }, { shown = deciding })
        inviteCards[i] = c
    end

    -- States C and D: the alliance, its guilds, this guild's role.
    local allyCard = board:Card("", { col = 1, shown = hasSite })
    local allyRole = textRow(allyCard, UI.SP.META, P.textSoft)
    local allyGuilds = textRow(allyCard, 12)
    local allyWarn = textRow(allyCard, UI.SP.META, P.red, { shown = function() return st.otherWorld end })
    local allyReadOnly = textRow(allyCard, UI.SP.META, P.textSoft, { shown = function() return not st.decide end })
    local takeBtn = Forms:Button(allyCard, L["Take the lead"], "primary")
    allyCard:Actions({ takeBtn }, { shown = function() return st.decide and st.site and st.site.leadOffer and st.mode ~= "leader" end })
    local allyLine = allyCard:Status()

    -- What this guild sends and receives, per item (the leader's off items locked, with why).
    local shareCard = board:Card(L["What this guild sends and receives"], { col = 2, shown = hasSite })
    local shareHead = CreateFrame("Frame", nil, shareCard)
    shareHead:SetSize(1, DESK_ROW_H)
    local shItem = UI:CreateText(shareHead, L["Item"], UI.SP.META, P.textSoft.r, P.textSoft.g, P.textSoft.b)
    shItem:SetPoint("LEFT", 0, 0)
    local shSend = UI:CreateText(shareHead, L["Sends"], UI.SP.META, P.textSoft.r, P.textSoft.g, P.textSoft.b)
    local shRecv = UI:CreateText(shareHead, L["Receives"], UI.SP.META, P.textSoft.r, P.textSoft.g, P.textSoft.b)
    shSend:SetPoint("RIGHT", shareHead, "RIGHT", -70, 0)
    shRecv:SetPoint("RIGHT", shareHead, "RIGHT", -2, 0)
    shareCard:Add(shareHead, { h = DESK_ROW_H, wide = true })
    local shareRows = {}
    local SHARE_SHOWN = { "chat", "room", "raids", "directory", "crafters", "bans", "map" }
    for _, item in ipairs(SHARE_SHOWN) do
        local row = CreateFrame("Frame", nil, shareCard)
        row:SetSize(1, DESK_ROW_H)
        row.label = UI:CreateText(row, "", 12, P.text.r, P.text.g, P.text.b)
        row.label:SetPoint("LEFT", 0, 0)
        row.label:SetPoint("RIGHT", row, "RIGHT", -150, 0)
        row.label:SetJustifyH("LEFT")
        -- Each switch's holder as narrow as its box, set under its column's header.
        local sendBox, recvBox = UI:CreateCheckbox(row, "", 18), UI:CreateCheckbox(row, "", 18)
        sendBox:SetSize(22, 18)
        recvBox:SetSize(22, 18)
        sendBox:SetPoint("RIGHT", row, "RIGHT", -84, 0)
        recvBox:SetPoint("RIGHT", row, "RIGHT", -16, 0)
        row.send, row.recv = sendBox.checkbox or sendBox, recvBox.checkbox or recvBox
        row.item = item
        shareCard:Add(row, { h = DESK_ROW_H, gap = 2, wide = true })
        shareRows[#shareRows + 1] = row
    end
    shareCard:Note(L["Changes reach guildos.me and the other guilds on the next companion upload."], { gap = 8 })
    local shareLine = shareCard:Status()

    -- The leader's items: what the alliance shares at all.
    local itemsCard = board:Card(L["The alliance's items"], { col = 2, shown = function() return st.mode == "leader" end })
    itemsCard:Note(L["What the whole alliance shares. An item off here is off for every guild."])
    local itemChecks = {}
    for _, item in ipairs(SHARE_SHOWN) do
        local chk = itemsCard:Check(GuildOS.AllianceDesk and GuildOS.AllianceDesk.ITEM_LABEL[item] or item, nil, { gap = 2 })
        itemChecks[item] = chk.checkbox or chk
    end
    local itemsLine = itemsCard:Status()

    -- Invite: a guild by its name, or an open code to hand over; the invites still open, each with Cancel.
    local invCard = board:Card(L["Invite a guild"], { col = 1, shown = function() return hasSite() and st.decide end })
    invCard:Note(L["Name a guild of this world, or get a code for its guild master."])
    local guildBox = makeInput(invCard, 200)
    local inviteBtn = Forms:Button(invCard, L["Invite"], "primary")
    invCard:Field(L["Guild name"], guildBox, { button = inviteBtn })
    local openCodeBox = makeInput(invCard, 200)
    openCodeBox:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    invCard:Field(L["Invite code"], openCodeBox, { shown = function() return st.openCode ~= nil end })
    local copyFS = textRow(invCard, UI.SP.META, P.textSoft, { shown = function() return st.openCode ~= nil end })
    local getCodeBtn = Forms:Button(invCard, L["Get a code"])
    invCard:Actions({ getCodeBtn })
    local sentFS = textRow(invCard, UI.SP.META, P.textSoft, { shown = function() return #st.sent > 0 end, gap = 8 })
    local cancelBtns = {}
    for i = 1, DESK_SENT do cancelBtns[i] = Forms:SmallButton(invCard, "", "ghost") end
    invCard:Flow(cancelBtns, { shown = function() return #st.sent > 0 end })
    local invLine = invCard:Status()

    -- Hand over, remove, leave, dissolve: set apart, in the danger colour (destructive-emphasis).
    local endCard = board:Card(L["Leave or hand over"], { col = 1, shown = function() return hasSite() and st.decide end })
    local whoBox = makeInput(endCard, 200)
    endCard:Field(L["Allied guild"], whoBox, { shown = function() return st.mode == "leader" end })
    local leadBtn = Forms:Button(endCard, L["Offer the lead"])
    local removeBtn = Forms:Button(endCard, L["Remove"])
    UI:SetButtonVariant(removeBtn, "danger")
    endCard:Flow({ leadBtn, removeBtn }, { shown = function() return st.mode == "leader" end })
    endCard:Note(L["The leading guild cannot leave: offer the lead first, or dissolve the alliance."],
        { gap = 8, shown = function() return st.mode == "leader" end })
    local leaveBtn = Forms:Button(endCard, L["Leave the alliance"])
    UI:SetButtonVariant(leaveBtn, "danger")
    local dissolveBtn = Forms:Button(endCard, L["Dissolve the alliance"])
    UI:SetButtonVariant(dissolveBtn, "danger")
    endCard:Actions({ leaveBtn, dissolveBtn })
    local endLine = endCard:Status()

    -- States E and F: family mode, configured on the site; and the family as one block of an open alliance.
    local famCard = board:Card(L["Family mode"], { col = 2, shown = function() return st.family end })
    local famFS = textRow(famCard, 12)
    local famSoft = textRow(famCard, UI.SP.META, P.textSoft)
    local movedFS = textRow(famCard, UI.SP.META, P.text, { gap = 8, shown = function() return st.familyMoved end })
    movedFS:SetText(L["The family is now the Alliance's family mode. Nothing changes for your guild, and it stays free."])
    local gotBtn = Forms:Button(famCard, L["Got it"])
    famCard:Flow({ gotBtn }, { shown = function() return st.familyMoved end })
    local famBtn = Forms:Button(famCard, L["Family health"])
    famCard:Actions({ famBtn })
    gotBtn:SetScript("OnClick", function() DESK():FamilyMovedSeen(); refresh() end)

    -- A code alone (chat only), pasted by an officer or read from the guild master's note: said here, so the screen is
    -- not blank.
    local pastedCard = board:Card(L["Alliance code"], { col = 2, shown = function() return st.code ~= nil and not hasSite() end })
    local pastedFS = textRow(pastedCard, UI.SP.META, P.textSoft)

    -- Where the chats show, for this player on this character (user-preferences).
    local chatCard = board:Card(L["Where the chats show"], { col = 2,
        shown = function() return st.chats ~= nil and #st.chats > 0 end })
    chatCard:Note(L["Your setting, on this character only. Each line carries the tag of the chat it came from."])
    local routeBtns, newBtns = {}, {}
    for i, chat in ipairs({ "family", "alliance" }) do
        routeBtns[i] = Forms:Button(chatCard, "")
        newBtns[i] = Forms:Button(chatCard, L["New chat window"])
        routeBtns[i].chat, newBtns[i].chat = chat, chat
        local function listed()
            for _, c in ipairs(st.chats or {}) do if c == chat then return true end end
            return false
        end
        chatCard:Flow({ routeBtns[i], newBtns[i] }, { gap = 6, shown = listed })
        -- Hidden, said under its button: nothing of that chat reaches this character.
        chatCard:Note(L["You will not see this chat."], { gap = 2, ink = P.red, shown = function()
            return listed() and CHAT() ~= nil and CHAT():Route(chat) == "off"
        end })
    end
    local chatLine = chatCard:Status()

    ------------------------------------------------------------------
    -- Actions
    ------------------------------------------------------------------
    local function ask(line, op, fields)
        local Desk = DESK()
        if not Desk then return end
        local id, why = Desk:Ask(op, fields)
        said(line, id, why)
        return id
    end
    createBtn:SetScript("OnClick", function()
        st.form = "create"
        for item, chk in pairs(startChecks) do
            chk:SetChecked(GuildOS.AllianceDesk.START_ITEMS[item] and true or false)
        end
        refresh()
    end)
    codeBtn:SetScript("OnClick", function() st.form = "code"; refresh() end)
    createCancel:SetScript("OnClick", function() st.form = nil; createLine:Clear(); refresh() end)
    codeCancel:SetScript("OnClick", function() st.form = nil; codeLine:Clear(); refresh() end)
    createGo:SetScript("OnClick", function()
        local Desk = DESK()
        if not Desk then return end
        local id, why = Desk:Ask("create", { name = nameBox:GetText(), tag = tagBox:GetText() })
        if not id then createLine:Fail(Desk.WhyText(why)); return end
        -- The items chosen go right after the create, in the same upload (the site runs them in order).
        local items, differs = {}, false
        for _, item in ipairs(Desk.ITEMS) do
            local chk = startChecks[item]
            items[item] = chk and (chk:GetChecked() and true or false) or Desk.START_ITEMS[item]
            if items[item] ~= Desk.START_ITEMS[item] then differs = true end
        end
        if differs then Desk:Ask("items", { items = items }) end
        st.form = nil
        said(allyLine, id)
    end)
    codeGo:SetScript("OnClick", function()
        local Desk = DESK()
        if not Desk then return end
        local id, why = Desk:Ask("accept", { code = strtrim(codeBox:GetText() or "") })
        if not id then codeLine:Fail(Desk.WhyText(why)); return end
        st.form = nil
        codeBox:SetText("")
        refresh()
    end)
    for i, c in ipairs(inviteCards) do
        c.accept:SetScript("OnClick", function()
            local inv = st.invites[i]
            if inv then ask(c.line, "accept", { invite = inv.id }) end
        end)
        c.decline:SetScript("OnClick", function()
            local inv = st.invites[i]
            if inv then DESK():Decline(inv.id); refresh() end
        end)
    end
    takeBtn:SetScript("OnClick", function() ask(allyLine, "takeLead") end)
    dismissBtn:SetScript("OnClick", function()
        for _, r in ipairs(st.refusals) do DESK():Dismiss(r.id) end
        refresh()
    end)

    -- A switch changed: the whole table goes, the newest replacing one still waiting.
    local function shareNow()
        local share = {}
        for _, item in ipairs(DESK().ITEMS) do
            local v = shareSeen and shareSeen[item]
            share[item] = { send = v and v.send or false, recv = v and v.recv or false }
        end
        for _, row in ipairs(shareRows) do
            share[row.item] = { send = row.send:GetChecked() and true or false, recv = row.recv:GetChecked() and true or false }
        end
        return share
    end
    for _, row in ipairs(shareRows) do
        local function changed() if not st.painting then ask(shareLine, "share", { share = shareNow() }) end end
        row.send.onChanged, row.recv.onChanged = changed, changed
    end
    for _, item in ipairs(SHARE_SHOWN) do
        itemChecks[item].onChanged = function()
            if st.painting then return end
            local items = {}
            for _, i in ipairs(DESK().ITEMS) do
                local chk = itemChecks[i]
                items[i] = chk and (chk:GetChecked() and true or false) or ((st.items or {})[i] == true)
            end
            ask(itemsLine, "items", { items = items })
        end
    end
    inviteBtn:SetScript("OnClick", function()
        local name = strtrim(guildBox:GetText() or "")
        if name == "" then invLine:Fail(L["Name the guild to invite."]); return end
        if ask(invLine, "invite", { guild = name }) then guildBox:SetText("") end
    end)
    getCodeBtn:SetScript("OnClick", function() ask(invLine, "invite", {}) end)
    for i, b in ipairs(cancelBtns) do
        b:SetScript("OnClick", function()
            local inv = st.sent[i]
            if inv then ask(invLine, "revoke", { invite = inv.id }) end
        end)
    end
    local function confirm(which, guild, line)
        deskDialogs()
        local data = { guild = guild, after = function(id, why) said(line, id, why) end }
        local name = guild or (st.site and st.site.name) or "?"
        if GuildOS.ShowDialog then
            local dlg = GuildOS:ShowDialog(which, name, nil, data)
            if dlg then dlg.data = data end
        end
    end
    leaveBtn:SetScript("OnClick", function() confirm("GUILDOS_ALLY_LEAVE", nil, endLine) end)
    dissolveBtn:SetScript("OnClick", function() confirm("GUILDOS_ALLY_DISSOLVE", nil, endLine) end)
    removeBtn:SetScript("OnClick", function()
        local g = strtrim(whoBox:GetText() or "")
        if g == "" then endLine:Fail(L["Name the allied guild."]); return end
        confirm("GUILDOS_ALLY_REMOVE", g, endLine)
    end)
    leadBtn:SetScript("OnClick", function()
        local g = strtrim(whoBox:GetText() or "")
        if g == "" then endLine:Fail(L["Name the allied guild."]); return end
        ask(endLine, "lead", { guild = g })
    end)
    famBtn:SetScript("OnClick", function() if host and host.SelectSub then host.SelectSub("family") end end)
    for i, b in ipairs(routeBtns) do
        if GuildOS.AllianceChat then GuildOS.AllianceChat.WireRouteButton(b, b.chat, function() refresh() end) end
        newBtns[i]:SetScript("OnClick", function()
            local id, err = CHAT():NewWindowFor(newBtns[i].chat)
            if id then chatLine:Ok(CHAT():RouteLabel(newBtns[i].chat)) else chatLine:Fail(err) end
            refresh()
        end)
    end

    ------------------------------------------------------------------
    -- Paint
    ------------------------------------------------------------------
    local function fit(b, text)
        b.label:SetText(text)
        b:SetWidth(math.ceil(tonumber(b.label:GetStringWidth()) or 60) + 24)
    end
    local function when(ts)
        return GuildOS.DateText and GuildOS:DateText(ts) or tostring(ts)
    end

    refresh = function()
        local Desk = DESK()
        if not Desk then return end
        local s = Desk:State()
        local F = GuildOS.Family
        st.site, st.mode, st.pasted, st.code = s.site, s.mode, s.pasted and true or false, s.code
        st.family = s.family and true or false
        st.familyMain = st.family and F and F:IsMain() or false
        -- A branch of a family is decided for by its main guild (the site refuses it: family-block).
        st.decide = Desk:CanDecide() and (not st.family or st.familyMain) and true or false
        st.invites = Desk:Invites()
        st.sent = st.decide and Desk:Sent() or {}
        st.pending = Desk:Pending()
        st.refusals = st.decide and Desk:Refusals() or {}
        st.companion = Desk:CompanionState()
        st.waitJoin = Desk:Waiting("create") or Desk:Waiting("accept")
        st.otherWorld = st.site ~= nil and Desk:OtherWorld()
        st.openCode, st.openUntil = nil, nil
        if st.decide then st.openCode, st.openUntil = Desk:OpenCode() end
        st.items = st.site and st.site.items or nil
        st.familyMoved = Desk.FamilyMovedDue and Desk:FamilyMovedDue() or false

        -- Waiting for the companion.
        local lines = {}
        for i, p in ipairs(st.pending) do
            if i > 5 then lines[#lines + 1] = string.format(L["+%d more"], #st.pending - 5); break end
            lines[#lines + 1] = "\194\183 " .. p.label
        end
        if #st.pending > 0 then
            waitFS:SetText(string.format(L["%d change(s) waiting for the companion: they go out when you log out or /reload."], #st.pending)
                .. "\n" .. table.concat(lines, "\n"))
        else
            waitFS:SetText("")
        end
        if st.companion == "on" then
            waitHint:SetText("")
        elseif st.companion == "off" then
            waitHint:SetText(L["The companion is off in Settings: changes stay on this computer until it is on again."])
        else
            waitHint:SetText(string.format(L["Without the companion, changes stay on this computer. The chat works; creating, inviting and changing items need it, or do it on %s."], "guildos.me"))
        end
        urlBox:SetText(COMPANION_URL)

        -- Refusals.
        local rl = {}
        for _, r in ipairs(st.refusals) do rl[#rl + 1] = r.label .. ": " .. r.why end
        refusedFS:SetText(table.concat(rl, "\n"))

        -- Empty state.
        if st.waitJoin then
            aloneFS:SetText(string.format(L["Waiting for the companion: %s."], Desk.Label(st.waitJoin)))
        elseif st.code then
            aloneFS:SetText(string.format(L["This guild is in the alliance %s. This client holds its code only, so the chat works and there is nothing to manage here."], st.code))
        else
            aloneFS:SetText(L["This guild is not in an alliance yet. An alliance joins independent guilds, up to 16, with chat, events, bans and crafters in common. It is free."])
        end
        pastedFS:SetText(st.pasted
            and L["This guild's alliance comes from a code pasted by hand: the chat only. It is set under Code and bans."]
            or L["The code was read from the guild master's public note. If the alliance was made on guildos.me, the rest shows here once the companion brings it, on this computer or an officer's."])
        if st.code then
            aloneSoft:SetText("")
        elseif st.decide then
            aloneSoft:SetText(#st.invites > 0 and L["An invite waits for this guild: see it beside."] or "")
        else
            aloneSoft:SetText(L["Ask your guild master, or an officer with the permission, to create or accept an alliance."])
        end

        -- Invites.
        for i, c in ipairs(inviteCards) do
            local inv = st.invites[i]
            if inv then
                c.fs:SetText(string.format(L["%s invited this guild to the alliance %s [%s]."], inv.from, inv.alliance, inv.tag))
                c.soft:SetText(string.format(L["Valid until %s. Accepting sends and receives only the chat and the room; the rest is switched on item by item."], when(inv.expiresAt))
                    .. (st.decide and "" or ("\n" .. L["Only the guild master or an officer with the permission accepts."])))
            end
        end

        -- The alliance.
        local site = st.site
        if site then
            local titleFS = rawget(allyCard, "title")
            if titleFS then GuildOS:SetTitleText(titleFS, string.format("%s [%s]", site.name or "?", site.tag or "?")) end
            allyRole:SetText(st.mode == "leader" and L["This guild leads the alliance."] or L["This guild is a member."])
            local mine = GuildOS.Alliance and GuildOS.Alliance:MyGuildName()
            local gl = {}
            for _, g in ipairs(site.guilds or {}) do
                local tags = {}
                if site.leader and GuildOS.SameGuildName(g.name, site.leader) then tags[#tags + 1] = L["leading guild"] end
                if g.self or (mine and GuildOS.SameGuildName(g.name, mine)) then tags[#tags + 1] = L["your guild"] end
                if F and F.IsFamilyGuild and F:IsFamilyGuild(g.name) then tags[#tags + 1] = L["family"] end
                gl[#gl + 1] = "\194\183 " .. g.name .. (#tags > 0 and ("  |cff" .. hex(P.textSoft) .. table.concat(tags, " \194\183 ") .. "|r") or "")
            end
            allyGuilds:SetText(#gl > 0 and table.concat(gl, "\n") or L["The guilds show after the next companion download."])
            allyWarn:SetText(L["This alliance has guilds in another world: the in-game chat may not reach them."])
            allyReadOnly:SetText(st.family and not st.familyMain
                and L["The family's main guild decides for the whole family. What you see here is read-only."]
                or L["Only the guild master, or an officer who manages the guild on guildos.me, changes the alliance from the game. What you see here is read-only."])
            if site.leadOffer and st.mode ~= "leader" then
                allyRole:SetText(allyRole:GetText() .. " " .. L["The leading guild offered this guild the lead."])
            end
            -- The switches: the queued change over the site's, the leader's off items locked with why.
            local waiting = Desk:Waiting("share")
            shareSeen = waiting and waiting.share or site.share or {}
            st.painting = true
            for _, row in ipairs(shareRows) do
                local v = shareSeen[row.item] or {}
                local locked = st.items ~= nil and st.items[row.item] == false
                row.label:SetText((Desk.ITEM_LABEL[row.item] or row.item)
                    .. (locked and ("  |cff" .. hex(P.textDim) .. L["(off for the whole alliance)"] .. "|r") or ""))
                row.send:SetChecked(v.send and not locked)
                row.recv:SetChecked(v.recv and not locked)
                for _, cb in ipairs({ row.send, row.recv }) do
                    if st.decide and not locked then cb:Enable() else cb:Disable() end
                end
            end
            local wItems = Desk:Waiting("items")
            local items = wItems and wItems.items or st.items or {}
            for item, chk in pairs(itemChecks) do
                chk:SetChecked(items[item] == true)
                if st.decide then chk:Enable() else chk:Disable() end
            end
            st.painting = false
        end

        -- Invite.
        openCodeBox:SetText(st.openCode or "")
        copyFS:SetText(st.openUntil and string.format(L["Hand this code to the other guild's guild master. Valid until %s."], when(st.openUntil)) or "")
        local sl = {}
        for i, b in ipairs(cancelBtns) do
            local inv = st.sent[i]
            b:SetShown(inv ~= nil)
            if inv then
                local age = inv.createdAt and GuildOS.TimeAgo and GuildOS:TimeAgo(inv.createdAt) or nil
                local what = inv.guild and string.format(L["Invite: %s"], inv.guild)
                    or L["Open invite: any guild with the code"]
                sl[#sl + 1] = "\194\183 " .. what .. (age and (" \194\183 " .. string.format(L["created %s"], age)) or "")
                fit(b, inv.guild and string.format(L["Cancel %s"], inv.guild) or string.format(L["Cancel open invite %d"], i))
            end
        end
        sentFS:SetText(#sl > 0 and (L["Invites sent, waiting for an answer:"] .. "\n" .. table.concat(sl, "\n")) or "")

        -- Leave or hand over.
        setShown(leaveBtn, st.mode == "member")
        setShown(dissolveBtn, st.mode == "leader")

        -- Family mode.
        if st.family and F then
            local fl = {}
            for _, g in ipairs(F:Guilds()) do
                fl[#fl + 1] = "\194\183 " .. tostring(g.name) .. "  |cff" .. hex(P.textSoft)
                    .. (g.main and L["main guild"] or L["branch"]) .. "|r"
            end
            famFS:SetText(table.concat(fl, "\n"))
            local soft = L["Ranks, roster and recruiting are shared across the family's guilds. Configured on guildos.me by the main guild's guild master."]
            if s.familyInAlliance and site then
                soft = soft .. "\n" .. string.format(L["The family sits in %s as one block. The main guild decides for it."], site.name or "?")
            end
            famSoft:SetText(soft)
        end

        -- The chats.
        local chats = {}
        if st.family then chats[#chats + 1] = "family" end
        if site or st.code then chats[#chats + 1] = "alliance" end
        st.chats = chats
        local Chat = CHAT()
        for _, b in ipairs(routeBtns) do
            if Chat then fit(b, Chat:RouteLabel(b.chat)) end
        end

        if board.Layout then board:Layout() end
    end
    if GuildOS.AllianceDesk and GuildOS.AllianceDesk.OnChange then
        GuildOS.AllianceDesk:OnChange(function() if panel:IsShown() then refresh() end end)
    end
    -- Its fields by name, for tools/alliance-panel.lua.
    panel.deskParts = { name = nameBox, tag = tagBox, code = codeBox, guild = guildBox, who = whoBox,
                        openCode = openCodeBox, shareRows = shareRows, items = itemChecks, start = startChecks }
    return refresh
end

----------------------------------------------------------------------
-- Entry point (UI/Features.lua)
----------------------------------------------------------------------
-- One place for the alliance (#617): Salão › Alliance for everyone, its management on Manage (the guild master or
-- an officer with the permission decides, the rest read), the family's health while the guild is in one, and the
-- hand-pasted code and the bans for the officers. The Officers' Room's entry opens Manage (UI/Rooms.lua).
local SUBTABS = {
    { key = "hall",   label = L["Overview"] },
    { key = "manage", label = L["Manage"] },
    { key = "family", label = L["Family"],
      cond = function() return GuildOS.FamilyHealth ~= nil and GuildOS.FamilyHealth:Shown() and true or false end },
    { key = "setup",  label = L["Code and bans"], officer = true },
}

function GuildOS:CreateAlliancePanel(parent, _mainFrame)
    parent.subPanels = {}
    parent.activeSub = nil

    -- Left-anchored: UI:FlowBar reads GetWidth, and a frame pinned on both
    -- sides reports a stale width in the frame its container was resized.
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetPoint("TOPLEFT", 10, -8)
    bar:SetSize(400, 28)
    UI:StyleSubTabBar(bar)

    local btns = {}
    local function selectSub(key)
        if not btns[key] then key = "hall" end
        parent.activeSub = key
        for k, info in pairs(parent.subPanels) do
            info.panel:SetShown(k == key)
        end
        for k, btn in pairs(btns) do btn:SetActive(k == key) end
        local info = parent.subPanels[key]
        if info and info.refresh then GuildOS:SafeCall(info.refresh) end
    end
    parent.SelectSub = selectSub

    for _, t in ipairs(SUBTABS) do
        local btn = UI:CreateTab(bar, t.label, TAB_MIN_W, true)
        btn:SetWidth(math.max(TAB_MIN_W, math.ceil(btn.label:GetStringWidth()) + TAB_PAD))
        btn:SetScript("OnClick", function() selectSub(t.key) end)
        btns[t.key] = btn
    end

    -- The officers' screen only for an officer; the bar flows what is shown.
    local function layoutTabs()
        local visible = {}
        for _, t in ipairs(SUBTABS) do
            local show = (not t.officer or GuildOS:IsOfficer()) and (not t.cond or t.cond())
            setShown(btns[t.key], show)
            if show then visible[#visible + 1] = btns[t.key] end
        end
        UI:FlowBar(bar, visible, { gap = 4, rowGap = 4, rowH = 28 })
    end

    -- Flush with the bar's left edge, UI.GAP under it, ending UI.GAP short of its right edge (#371). The Officers'
    -- Room's setup lays its parchment cards on the wood there (UI/Forms.lua, the mockup's "Alliance code").
    local function makeSubPanel()
        local p = CreateFrame("Frame", nil, parent)
        p:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -UI.GAP)
        p:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -(10 + UI.GAP), 10)
        p:Hide()
        return p
    end

    local builders = {
        hall = BuildHall, setup = BuildSetup,
        manage = function(p) return BuildDesk(p, parent) end,
        family = function(p) return GuildOS.CreateFamilyPanel and GuildOS:CreateFamilyPanel(p) or nil end,
    }
    flexHints = {}
    for _, t in ipairs(SUBTABS) do
        local p = makeSubPanel(t.key)
        parent.subPanels[t.key] = { panel = p, refresh = builders[t.key](p) }
    end
    local myHints = flexHints
    flexHints = nil
    -- Opened from a room entry that names a sub-tab, the room's row is the only row of tabs (#445).
    UI:CollapsibleSubBar(parent, bar, function()
        local frames = {}
        for k, info in pairs(parent.subPanels) do frames[k] = info.panel end
        return frames
    end, { 0, -UI.GAP })

    parent:SetScript("OnShow", function()
        layoutTabs()
        local want = parent.activeSub
        if not want or not btns[want]:IsShown() then want = "hall" end
        selectSub(want)
    end)

    UI:MakeResponsive(parent, function(_, w, h)
        bar:SetWidth(math.max(TAB_MIN_W, w - 20))
        layoutTabs()
        -- The setup's cards at its area's width and height (its anchors say so; the game says so a frame later).
        local areaH = h - 8 - 10 - (bar:IsShown() and ((tonumber(bar:GetHeight()) or 28) + UI.GAP) or 0)
        for _, key in ipairs({ "setup", "manage", "family" }) do
            local info = parent.subPanels[key]
            local b = info and rawget(info.panel, "board")
            if type(b) == "table" and b.Layout then
                b:Layout(w - 20 - UI.GAP - (tonumber(UI.SCROLL_GUTTER) or 12), areaH)
            end
        end
        local hintW = math.max(220, w - 40)
        for _, fs in ipairs(myHints) do fs:SetWidth((UI.OnPaper and UI:OnPaper(fs)) and (hintW - 28) or hintW) end
    end)
end
