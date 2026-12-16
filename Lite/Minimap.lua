----------------------------------------------------------------------
-- GuildOS Lite - the minimap button (issue #480)
-- The game's own minimap button: 31x31, the round background, the icon at 20x20 (Media/lite-minimap, the Lite
-- shield alone, cut round: the whole logo was a blob at that size), the tracking border over it and the zoom
-- button's highlight. The icon is masked round where the client can; elsewhere its edge is trimmed. A click opens Lite's page of the game's Options; drag it around the minimap. Where it sits and
-- whether it shows are the account's, in GuildOSDB.minimap, as the full addon's button keeps them.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)

local CreateFrame = GuildOS.CountedCreateFrame
local L = GuildOS.L

local ICON = "Interface\\AddOns\\GuildOSLite\\Media\\lite-minimap"
local DEFAULT_ANGLE = 215
local RADIUS_PAD = 5

local function cfg()
    if type(GuildOSDB) ~= "table" then return { hide = false } end
    if type(GuildOSDB.minimap) ~= "table" then GuildOSDB.minimap = { hide = false } end
    return GuildOSDB.minimap
end

local function place(btn, angle)
    local a = math.rad(angle or cfg().angle or DEFAULT_ANGLE)
    local r = (Minimap:GetWidth() / 2) + RADIUS_PAD
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

function GuildOS:CreateMinimapButton()
    if self.minimapButton or not Minimap then return end
    local b = CreateFrame("Button", "GuildOSLiteMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON)
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", 7, -5)
    local masked = false
    if b.CreateMaskTexture and icon.AddMaskTexture then
        local ok, mask = pcall(b.CreateMaskTexture, b)
        if ok and mask then
            mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            mask:SetAllPoints(icon)
            masked = pcall(icon.AddMaskTexture, icon, mask)
        end
    end
    if not masked then icon:SetTexCoord(0.05, 0.95, 0.05, 0.95) end   -- the icon is round already: trim its rim
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    b:SetScript("OnClick", function() GuildOS:OpenLiteOptions() end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function(btn)
            local mx, my = Minimap:GetCenter()
            if not mx then return end
            local scale = Minimap:GetEffectiveScale()
            local cx, cy = GetCursorPosition()
            local angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360
            cfg().angle = angle
            place(btn, angle)
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("GuildOS Lite")
        GameTooltip:AddLine(L["Click: settings. Drag: move."], 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    place(b)
    b:SetShown(not cfg().hide)
    self.minimapButton = b
end

function GuildOS:ToggleMinimapButton()
    local c = cfg()
    c.hide = not c.hide
    if self.minimapButton then self.minimapButton:SetShown(not c.hide) end
    return not c.hide
end

function GuildOS:SetMinimapShown(shown)
    cfg().hide = not shown
    if self.minimapButton then self.minimapButton:SetShown(shown and true or false) end
end
