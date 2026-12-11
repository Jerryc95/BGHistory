-- Left column: pick a battleground, all of them, or (for the versus view) world PvP.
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

    b:SetScript("OnClick", function(self)
        if self.scope == "bg" then UI:SelectBG(self.bg) else UI:SelectScope(self.scope) end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.label)
        if UI.view == "versus" then
            GameTooltip:AddDoubleLine("Kills, all characters", self.kills, 1, 1, 1, 1, 1, 1)
            GameTooltip:AddDoubleLine("Deaths, all characters", self.deaths, 1, 1, 1, 1, 1, 1)
        else
            GameTooltip:AddDoubleLine("This character", ("%d-%d"):format(self.wins, self.losses), 1, 1, 1, 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    rows[i] = b
    return b
end

function UI:RefreshBattlegroundList()
    local versus = self.view == "versus"
    panel.title:SetText(versus and "PvP" or "Battlegrounds")
    local entries = {}
    local function add(label, scope, bg)
        entries[#entries + 1] = { label = label, scope = scope, bg = bg }
    end
    if versus then
        add("All PvP", "all")
        add(ns.WORLD, "world")
    end
    add("All Battlegrounds", "bg")
    for _, bg in ipairs(ns.Stats:Battlegrounds()) do add(bg, "bg", bg) end

    for i, e in ipairs(entries) do
        local row = rows[i] or CreateRow(i)
        row.label, row.scope, row.bg = e.label, e.scope, e.bg
        row.name:SetText(e.label)

        local played
        if versus then
            local _, total = ns.Stats:Versus({ scope = e.scope, bg = e.bg })
            row.kills, row.deaths = total.k, total.d
            played = total.k + total.d > 0
            row.rate:SetText(played and ("%d-%d"):format(total.k, total.d) or "")
            UI.SetColor(row.rate, total.k >= total.d and UI.GREEN or UI.RED)
        else
            local s = ns.Stats:Get({ char = ns.charKey, bg = e.bg })
            row.wins, row.losses = s.wins, s.losses
            played = s.games > 0
            row.rate:SetText(s.winRate and UI.FormatPercent(s.winRate) or "")
            UI.SetColor(row.rate, UI.RateColor(s.winRate))
        end

        UI.SetColor(row.name, not e.bg and UI.GOLD or not played and UI.GREY or nil)
        row.selected:SetShown(row.bg == self.selectedBG and (not versus or row.scope == self.scope))
        row:Show()
    end
    for i = #entries + 1, #rows do rows[i]:Hide() end
    content:SetHeight(#entries * ROW_HEIGHT)
end
