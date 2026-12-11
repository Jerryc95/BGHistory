-- Bottom right: scrollable list of recent matches.
local _, ns = ...
local UI = ns.UI

local ROW_HEIGHT = 16
local LIMIT = 300

-- key, header, width, justify
local COLUMNS = {
    { "date", "Date", 62, "LEFT" },
    { "bg", "Battleground", 128, "LEFT" },
    { "result", "Result", 40, "LEFT" },
    { "side", "Side", 52, "LEFT" },
    { "kb", "KB", 28, "RIGHT" },
    { "hk", "HK", 32, "RIGHT" },
    { "deaths", "D", 28, "RIGHT" },
    { "dur", "Length", 44, "RIGHT" },
    { "char", "Character", 88, "LEFT" },
}

local RESULT = {
    win = { "Win", UI.GREEN },
    loss = { "Loss", UI.RED },
    draw = { "Draw", UI.GREY },
    unknown = { "?", UI.GREY },
}

local panel = UI.Panel(UI.frame, "Recent matches")
panel:SetPoint("TOPLEFT", UI.statsPanel, "BOTTOMLEFT", 0, -8)
panel:SetPoint("BOTTOMRIGHT", UI.frame, "BOTTOMRIGHT", -12, 12)
UI:AddToView("matches", panel)

local allChars = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
allChars:SetSize(22, 22)
allChars:SetPoint("TOPRIGHT", -110, -4)
local allCharsLabel = UI.Text(panel, "GameFontHighlightSmall")
allCharsLabel:SetPoint("LEFT", allChars, "RIGHT", 2, 0)
allCharsLabel:SetText("All characters")
allChars:SetScript("OnClick", function(self)
    UI.allCharacters = self:GetChecked() and true or false
    UI:RefreshMatchList()
end)

-- Column headers
local x = 12
for _, col in ipairs(COLUMNS) do
    local fs = UI.Text(panel, "GameFontNormalSmall", col[4])
    fs:SetPoint("TOPLEFT", x, -30)
    fs:SetWidth(col[3] - 4)
    fs:SetText(col[2])
    x = x + col[3]
end

local scroll = UI.ScrollArea(panel, 502)
scroll:SetPoint("TOPLEFT", 8, -46)
scroll:SetPoint("BOTTOMRIGHT", -28, 8)
local content = scroll.content

local empty = UI.Text(panel, "GameFontDisable", "CENTER")
empty:SetPoint("CENTER", 0, -10)
empty:SetText("No matches recorded yet. Go win one!")

local rows = {}

local function ShowTooltip(row)
    local m = row.match
    if not m then return end
    GameTooltip:SetOwner(row, "ANCHOR_CURSOR")
    GameTooltip:AddLine(m.bg)
    GameTooltip:AddLine(date("%A, %B %d %Y at %H:%M", m.t), 1, 1, 1)
    local function line(label, value)
        if value ~= nil then GameTooltip:AddDoubleLine(label, value, 0.8, 0.8, 0.8, 1, 1, 1) end
    end
    line("Character", m.char)
    line("Killing blows", m.kb)
    line("Honorable kills", m.hk)
    line("Deaths", m.deaths)
    line("Honor gained", m.honor)
    line("Damage done", m.dmg and UI.FormatNumber(m.dmg))
    line("Healing done", m.heal and UI.FormatNumber(m.heal))
    line("Length", m.dur and ns.FormatDuration(m.dur))
    if m.rated then GameTooltip:AddLine("Rated battleground", UI.GOLD[1], UI.GOLD[2], UI.GOLD[3]) end
    if m.brawl then GameTooltip:AddLine("Brawl", UI.GOLD[1], UI.GOLD[2], UI.GOLD[3]) end
    GameTooltip:Show()
end

local function CreateRow(i)
    local row = CreateFrame("Button", nil, content)
    row:SetSize(502, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    if i % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.04)
    end
    row.cols = {}
    local cx = 4
    for _, col in ipairs(COLUMNS) do
        local fs = UI.Text(row, "GameFontHighlightSmall", col[4])
        fs:SetPoint("LEFT", cx, 0)
        fs:SetWidth(col[3] - 4)
        row.cols[col[1]] = fs
        cx = cx + col[3]
    end
    row:SetScript("OnEnter", ShowTooltip)
    row:SetScript("OnLeave", GameTooltip_Hide)
    rows[i] = row
    return row
end

local function Num(v) return v ~= nil and tostring(v) or "-" end

function UI:RefreshMatchList()
    allChars:SetChecked(self.allCharacters)
    local filter = { bg = self.selectedBG, char = not self.allCharacters and ns.charKey or nil }
    local list = ns.Stats:Recent(filter, LIMIT)

    for i, m in ipairs(list) do
        local row = rows[i] or CreateRow(i)
        row.match = m
        local c = row.cols
        c.date:SetText(date("%b %d", m.t))
        c.bg:SetText(m.bg)
        local r = RESULT[m.result] or RESULT.unknown
        c.result:SetText(r[1])
        UI.SetColor(c.result, r[2])
        c.side:SetText(ns.FACTION_NAME[m.faction] or "-")
        UI.SetColor(c.side, ns.FACTION_COLOR[m.faction])
        c.kb:SetText(Num(m.kb))
        c.hk:SetText(Num(m.hk))
        c.deaths:SetText(Num(m.deaths))
        c.dur:SetText(m.dur and ns.FormatDuration(m.dur) or "-")
        c.char:SetText((m.char or "-"):match("^[^%-]+") or "-")
        row:Show()
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    content:SetHeight(math.max(#list * ROW_HEIGHT, 1))
    empty:SetShown(#list == 0)
end
