----------------------------------------------------------------------
-- Guild OS - /gos style preview (issue #122; the Salão's phase 3, #449)
-- Every texture of the look (Media/Salao, Core/Style.lua's ART) side by side, each with its name, on the
-- wood: a texture the client failed to load shows as an empty square here, before it shows on a screen.
----------------------------------------------------------------------
local Style = GuildOS.Style
local L = GuildOS.L

function Style:PreviewRows()
    local names = {}
    for name in pairs(self.ART) do names[#names + 1] = name end
    table.sort(names)
    local rows = {}
    for _, name in ipairs(names) do rows[#rows + 1] = { role = name, file = self.ART[name], has = true } end
    return rows
end

function Style:ShowPreview()
    local UI, C = GuildOS.UI, GuildOS.Colors
    local f = self.previewFrame
    if not f then
        f = UI:CreatePanel(UIParent, "GuildOSStylePreview")
        f:SetSize(720, 520)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", function(frame) frame:StartMoving() end)
        f:SetScript("OnDragStop", function(frame) frame:StopMovingOrSizing() end)
        local title = UI:CreateText(f, L["Style preview"], 13, C.gold.r, C.gold.g, C.gold.b)
        title:SetPoint("TOPLEFT", 12, -10)
        local close = UI:CreateCloseButton(f)
        close:SetPoint("TOPRIGHT", -6, -6)
        close:SetScript("OnClick", function() f:Hide() end)
        local scroll, child = UI:CreateScrollFrame(f, "GuildOSStylePreviewScroll")
        scroll:SetPoint("TOPLEFT", 10, -34)
        scroll:SetPoint("BOTTOMRIGHT", -14, 10)
        child:SetWidth(680)
        local y = 0
        for i, r in ipairs(self:PreviewRows()) do
            local col = (i - 1) % 2
            if col == 0 and i > 1 then y = y + 70 end
            local x = col * 340
            local tex = child:CreateTexture(nil, "ARTWORK")
            tex:SetPoint("TOPLEFT", x, -y)
            tex:SetSize(96, 60)
            tex:SetTexture(r.file)
            local label = UI:CreateText(child, r.role .. "\n" .. r.file:match("[^\\]+$"), 11, C.text.r, C.text.g, C.text.b)
            label:SetPoint("TOPLEFT", x + 104, -y)
            label:SetWidth(230)
            label:SetJustifyH("LEFT")
        end
        child:SetHeight(y + 70)
        self.previewFrame = f
    end
    f:Show()
end
