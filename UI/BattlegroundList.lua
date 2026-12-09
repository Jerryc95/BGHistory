-- Left column: pick a battleground (or all of them).
local _, ns = ...
local UI = ns.UI

local ROW_HEIGHT = 22
local WIDTH = 200

local panel = UI.Panel(UI.frame, "Battlegrounds")
panel:SetPoint("TOPLEFT", 12, -32)
panel:SetPoint("BOTTOMLEFT", 12, 12)
panel:SetWidth(WIDTH + 30)

local scroll = UI.ScrollArea(panel, WIDTH)
scroll:SetPoint("TOPLEFT", 8, -30)
scroll:SetPoint("BOTTOMRIGHT", -28, 8)
local content = scroll.content

local rows = {}

local function CreateRow(i)
    local b = CreateFrame("Button", nil, content)
    b:SetSize(WIDTH, ROW_HEIGHT)
    b:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    b.selected = b:CreateTexture(nil, "BACKGROUND")
    b.selected:SetAllPoints()
    b.selected:SetColorTexture(1, 0.82, 0, 0.18)

    b.name = UI.Text(b, "GameFontHighlight")
    b.name:SetPoint("LEFT", 6, 0)
    b.name:SetPoint("RIGHT", -52, 0)

    b.rate = UI.Text(b, "GameFontHighlightSmall", "RIGHT")
    b.rate:SetPoint("RIGHT", -4, 0)
    b.rate:SetWidth(48)

    b:SetScript("OnClick", function(self) UI:SelectBG(self.bg) end)
    b:SetScript("OnEnter", function(self)
        local s = self.stats
        if not s then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.bg or "All Battlegrounds")
        GameTooltip:AddDoubleLine("This character", ("%d-%d"):format(s.wins, s.losses), 1, 1, 1, 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    rows[i] = b
    return b
end

function UI:RefreshBattlegroundList()
    local entries = { false } -- false = "All Battlegrounds"
    for _, bg in ipairs(ns.Stats:Battlegrounds()) do entries[#entries + 1] = bg end

    for i, bg in ipairs(entries) do
        local row = rows[i] or CreateRow(i)
        row.bg = bg or nil
        local s = ns.Stats:Get({ char = ns.charKey, bg = row.bg })
        row.stats = s
        row.name:SetText(bg or "All Battlegrounds")
        UI.SetColor(row.name, bg and (s.games > 0 and { 1, 1, 1 } or UI.GREY) or UI.GOLD)
        row.rate:SetText(s.winRate and UI.FormatPercent(s.winRate) or "")
        UI.SetColor(row.rate, UI.RateColor(s.winRate))
        row.selected:SetShown(row.bg == self.selectedBG)
        row:Show()
    end
    for i = #entries + 1, #rows do rows[i]:Hide() end
    content:SetHeight(#entries * ROW_HEIGHT)
end
