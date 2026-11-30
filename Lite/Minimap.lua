----------------------------------------------------------------------
-- GuildOS Lite - the minimap button (issue #480)
-- The Lite logo (Media/lite-logo, the one piece of art Lite ships) in the game's own minimap button border and
-- highlight. A click opens Lite's page of the game's Options; drag it around the minimap. Where it sits and
-- whether it shows are the account's, in GuildOSDB.minimap, as the full addon's button keeps them.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)

local CreateFrame = GuildOS.CountedCreateFrame
local L = GuildOS.L

local ICON = "Interface\\AddOns\\GuildOSLite\\Media\\lite-logo"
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
    local icon = b:CreateTexture(nil, "BACKGROUND")
    icon:SetTexture(ICON)
    icon:SetSize(22, 22)
    icon:SetPoint("CENTER", 0, 1)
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
