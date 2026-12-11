-- The "Vs. class" view: kills on and deaths to each enemy class, for
-- characters of the class you are playing and for all your characters.
local _, ns = ...
local UI = ns.UI

local ROW_HEIGHT = 22
local CLASS_X, CLASS_W = 14, 150
local GROUP_X = { 172, 358 }
local COL_W = 54

local GREY_LABEL = { 0.85, 0.85, 0.85 }

local panel = UI.Panel(UI.frame, "Vs. class")
panel:SetPoint("TOPLEFT", UI.frame, "TOPLEFT", 250, UI.CONTENT_TOP)
panel:SetPoint("BOTTOMRIGHT", UI.frame, "BOTTOMRIGHT", -12, 12)
UI.versusPanel = panel
UI:AddToView("versus", panel)

local function ClassColor(class)
    local c = C_ClassColor and C_ClassColor.GetClassColor and C_ClassColor.GetClassColor(class)
        or RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    return c and { c.r, c.g, c.b } or GREY_LABEL
end

local function ClassName(class)
    return LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]
        or class:sub(1, 1) .. class:sub(2):lower()
end

-- The classes this client has, plus any we have counts for, by name.
local function Classes(...)
    local list, have = {}, { [ns.UNKNOWN_CLASS] = true }
    local function add(class)
        if class and not have[class] then
            have[class] = true
            list[#list + 1] = class
        end
    end
    if GetNumClasses and GetClassInfo then
        for i = 1, GetNumClasses() do
            local _, class = GetClassInfo(i)
            add(class)
        end
    end
    for _, rows in ipairs({ ... }) do
        for class in pairs(rows) do add(class) end
    end
    table.sort(list, function(a, b) return ClassName(a) < ClassName(b) end)
    return list
end

-- Column headings
local groupTitles = {}
for g, x in ipairs(GROUP_X) do
    local title = UI.Text(panel, "GameFontNormal", "RIGHT")
    title:SetPoint("TOPLEFT", x, -34)
    title:SetWidth(COL_W * 3)
    groupTitles[g] = title
    for i, text in ipairs({ "Kills", "Deaths", "K/D" }) do
        local fs = UI.Text(panel, "GameFontNormalSmall", "RIGHT")
        fs:SetPoint("TOPLEFT", x + (i - 1) * COL_W, -54)
        fs:SetWidth(COL_W)
        fs:SetText(text)
    end
end
groupTitles[2]:SetText("All characters vs.")

local rows = {}
panel.rows = rows

local function CreateRow(i)
    local row = CreateFrame("Frame", nil, panel)
    row:SetSize(514, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 8, -70 - (i - 1) * ROW_HEIGHT)
    if i % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.04)
    end
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", CLASS_X - 8, 0)
    row.name = UI.Text(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", CLASS_X + 14, 0)
    row.name:SetWidth(CLASS_W - 22)

    row.groups = {}
    for g, x in ipairs(GROUP_X) do
        local cells = {}
        for c, key in ipairs({ "k", "d", "ratio" }) do
            local fs = UI.Text(row, "GameFontHighlight", "RIGHT")
            fs:SetPoint("LEFT", x - 8 + (c - 1) * COL_W, 0)
            fs:SetWidth(COL_W)
            cells[key] = fs
        end
        row.groups[g] = cells
    end
    rows[i] = row
    return row
end

local function FillGroup(cells, e)
    if not e or e.k + e.d == 0 then
        for _, fs in pairs(cells) do
            fs:SetText("-")
            UI.SetColor(fs, UI.GREY)
        end
        return
    end
    cells.k:SetText(UI.FormatNumber(e.k))
    cells.d:SetText(UI.FormatNumber(e.d))
    UI.SetColor(cells.k)
    UI.SetColor(cells.d)
    cells.ratio:SetText(("%.2f"):format(e.d > 0 and e.k / e.d or e.k))
    UI.SetColor(cells.ratio, e.k > e.d and UI.GREEN or e.k < e.d and UI.RED or nil)
end

local note = UI.Text(panel, "GameFontDisableSmall")
note:SetPoint("BOTTOMLEFT", 14, 12)
note:SetPoint("BOTTOMRIGHT", -14, 12)
note:SetWordWrap(true)
note:SetText("Your killing blows, and who killed you. In battlegrounds the game hides this from addons, so " .. ns.title .. " works it out from your target and nearby nameplates.")

local PLACE = { all = "All PvP", world = ns.WORLD }

function UI:RefreshVersus()
    local scope, bg = self.scope, self.selectedBG
    panel.title:SetText("Vs. class: " .. (PLACE[scope] or bg or "All Battlegrounds"))

    local myClass = ns.db.characters[ns.charKey] and ns.db.characters[ns.charKey].class
    local mine, mineTotal = ns.Stats:Versus({ class = myClass, scope = scope, bg = bg })
    local all, allTotal = ns.Stats:Versus({ scope = scope, bg = bg })
    if myClass then
        groupTitles[1]:SetText(ClassName(myClass) .. " vs.")
        UI.SetColor(groupTitles[1], ClassColor(myClass))
    end

    local i = 0
    local function line(name, color, icon, a, b)
        i = i + 1
        local row = rows[i] or CreateRow(i)
        row.name:SetText(name)
        UI.SetColor(row.name, color)
        row.icon:SetTexture(icon)
        FillGroup(row.groups[1], a)
        FillGroup(row.groups[2], b)
        row:Show()
    end

    for _, class in ipairs(Classes(mine, all)) do
        line(ClassName(class), ClassColor(class),
            "Interface\\Icons\\ClassIcon_" .. class:sub(1, 1) .. class:sub(2):lower(), mine[class], all[class])
    end
    if all[ns.UNKNOWN_CLASS] then
        line("Not identified", UI.GREY, nil, mine[ns.UNKNOWN_CLASS], all[ns.UNKNOWN_CLASS])
    end
    line("Total", UI.GOLD, nil, mineTotal, allTotal)
    for j = i + 1, #rows do rows[j]:Hide() end
end
