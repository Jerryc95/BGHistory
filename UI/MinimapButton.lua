-- Draggable minimap button. Left-click toggles the window; drag to move it.
local _, ns = ...
local UI = ns.UI

local button

local function UpdatePosition()
    local angle = math.rad(ns.db.settings.minimapAngle or 200)
    local radius = (Minimap:GetWidth() / 2) + 10
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function OnDragUpdate()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    px, py = px / scale, py / scale
    ns.db.settings.minimapAngle = math.deg(math.atan2(py - my, px - mx)) % 360
    UpdatePosition()
end

function UI:InitMinimapButton()
    if button or not Minimap then return end

    button = CreateFrame("Button", "BGHistoryMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("TOPLEFT", 7, -5)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetTexture(UI.ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetPoint("TOPLEFT", 7, -6)

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")

    button:SetScript("OnClick", function() UI:Toggle() end)
    button:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", OnDragUpdate) end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", function(self)
        local s = ns.Stats:Get({ char = ns.charKey })
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("BGHistory")
        GameTooltip:AddDoubleLine("Record", ("%d-%d"):format(s.wins, s.losses), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine("Win rate", UI.FormatPercent(s.winRate), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddLine("Click to open. Drag to move.", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)

    self:UpdateMinimapButton()
end

function UI:UpdateMinimapButton()
    if not button then return end
    button:SetShown(ns.db.settings.minimap)
    UpdatePosition()
end
