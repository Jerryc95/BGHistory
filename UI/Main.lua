-- Main window and shared UI helpers.
local _, ns = ...

local UI = {}
ns.UI = UI

UI.selectedBG = nil       -- nil = all battlegrounds
UI.allCharacters = false  -- recent matches: this character or the whole account

UI.ICON = "Interface\\Icons\\INV_BannerPVP_02"
UI.GREEN = { 0.30, 0.85, 0.30 }
UI.RED = { 0.90, 0.30, 0.30 }
UI.GOLD = { 1.00, 0.82, 0.00 }
UI.GREY = { 0.60, 0.60, 0.60 }

local BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

function UI.Panel(parent, title)
    local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    p:SetBackdrop(BACKDROP)
    p:SetBackdropColor(0, 0, 0, 0.45)
    p:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    if title then
        p.title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        p.title:SetPoint("TOPLEFT", 12, -10)
        p.title:SetText(title)
    end
    return p
end

function UI.Text(parent, template, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

function UI.SetColor(fs, c)
    if c then fs:SetTextColor(c[1], c[2], c[3]) else fs:SetTextColor(1, 1, 1) end
end

function UI.FormatNumber(n)
    if n == nil then return "-" end
    if BreakUpLargeNumbers then return BreakUpLargeNumbers(math.floor(n + 0.5)) end
    return tostring(math.floor(n + 0.5))
end

function UI.FormatPercent(p)
    if p == nil then return "-" end
    return ("%.1f%%"):format(p * 100)
end

function UI.RateColor(p)
    if p == nil then return UI.GREY end
    return p >= 0.5 and UI.GREEN or UI.RED
end

-- A scroll area with a content frame sized to `width`. Content height is set by the caller.
function UI.ScrollArea(parent, width)
    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(width, 1)
    scroll:SetScrollChild(content)
    scroll.content = content
    return scroll
end

---------------------------------------------------------------------------
-- Main frame
---------------------------------------------------------------------------

local frame = CreateFrame("Frame", "BGHistoryFrame", UIParent, "BasicFrameTemplateWithInset")
UI.frame = frame
frame:SetSize(800, 520)
frame:SetPoint("CENTER")
frame:SetFrameStrata("HIGH")
frame:SetToplevel(true)
frame:SetClampedToScreen(true)
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
frame:Hide()
tinsert(UISpecialFrames, "BGHistoryFrame") -- close with Escape

frame.titleText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
if frame.TitleBg then
    frame.titleText:SetPoint("CENTER", frame.TitleBg, "CENTER", 0, 0)
else
    frame.titleText:SetPoint("TOP", 0, -5)
end
frame.titleText:SetText("BGHistory")

frame:SetScript("OnShow", function() UI:Refresh() end)

function UI:Toggle()
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

function UI:Refresh()
    if not frame:IsShown() or not ns.db then return end
    if self.RefreshBattlegroundList then self:RefreshBattlegroundList() end
    if self.RefreshStats then self:RefreshStats() end
    if self.RefreshMatchList then self:RefreshMatchList() end
end

function UI:SelectBG(bg)
    self.selectedBG = bg
    self:Refresh()
end
