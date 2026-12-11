-- Top right: totals for the selected battleground, this character vs account.
local _, ns = ...
local UI = ns.UI

local ROW_HEIGHT = 18
local LABEL_W, COL_W = 112, 70

local function Streak(s)
    if s.streak > 0 then return ("%d %s"):format(s.streak, s.streak == 1 and "win" or "wins"), UI.GREEN end
    if s.streak < 0 then return ("%d %s"):format(-s.streak, s.streak == -1 and "loss" or "losses"), UI.RED end
    return "-"
end

local function FactionRate(s, f)
    local games = s.factionGames[f]
    if games == 0 then return "-" end
    local rate = s.factionWins[f] / games
    return ("%s (%d)"):format(UI.FormatPercent(rate), games), UI.RateColor(rate)
end

local function Avg(total, games)
    if games == 0 then return "-" end
    return UI.FormatNumber(total) .. ("  |cff999999%.1f|r"):format(total / games)
end

local LEFT = {
    { "Games", function(s) return UI.FormatNumber(s.games) end },
    { "Wins", function(s) return UI.FormatNumber(s.wins), UI.GREEN end },
    { "Losses", function(s) return UI.FormatNumber(s.losses), UI.RED end },
    { "Win rate", function(s) return UI.FormatPercent(s.winRate), UI.RateColor(s.winRate) end },
    { "Current streak", Streak },
    { "Best win streak", function(s) return s.bestStreak > 0 and UI.FormatNumber(s.bestStreak) or "-" end },
    { "Average length", function(s) return s.avgDuration and ns.FormatDuration(s.avgDuration) or "-" end },
}

local RIGHT = {
    { "Killing blows", function(s) return Avg(s.kb, s.statGames) end },
    { "Honorable kills", function(s) return Avg(s.hk, s.statGames) end },
    { "Deaths", function(s) return Avg(s.deaths, s.statGames) end },
    { "KB / death", function(s) return s.kd and ("%.2f"):format(s.kd) or "-" end },
    { "Honor gained", function(s) return s.honor > 0 and UI.FormatNumber(s.honor) or "-" end },
    { "As Alliance", function(s) return FactionRate(s, ns.FACTION.ALLIANCE) end },
    { "As Horde", function(s) return FactionRate(s, ns.FACTION.HORDE) end },
}

local panel = UI.Panel(UI.frame, "All Battlegrounds")
panel:SetPoint("TOPLEFT", UI.frame, "TOPLEFT", 250, UI.CONTENT_TOP)
panel:SetPoint("TOPRIGHT", UI.frame, "TOPRIGHT", -12, UI.CONTENT_TOP)
panel:SetHeight(196)
UI.statsPanel = panel
UI:AddToView("matches", panel)

local cells = {}

local function BuildHalf(rowsDef, x)
    local hdrChar = UI.Text(panel, "GameFontNormalSmall", "RIGHT")
    hdrChar:SetPoint("TOPLEFT", x + LABEL_W, -34)
    hdrChar:SetWidth(COL_W)
    hdrChar:SetText("Character")
    local hdrAcct = UI.Text(panel, "GameFontNormalSmall", "RIGHT")
    hdrAcct:SetPoint("TOPLEFT", x + LABEL_W + COL_W, -34)
    hdrAcct:SetWidth(COL_W)
    hdrAcct:SetText("Account")

    for i, def in ipairs(rowsDef) do
        local y = -50 - (i - 1) * ROW_HEIGHT
        local label = UI.Text(panel, "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", x, y)
        label:SetWidth(LABEL_W)
        label:SetText(def[1])
        UI.SetColor(label, { 0.85, 0.85, 0.85 })

        local char = UI.Text(panel, "GameFontHighlightSmall", "RIGHT")
        char:SetPoint("TOPLEFT", x + LABEL_W, y)
        char:SetWidth(COL_W)
        local acct = UI.Text(panel, "GameFontHighlightSmall", "RIGHT")
        acct:SetPoint("TOPLEFT", x + LABEL_W + COL_W, y)
        acct:SetWidth(COL_W)

        cells[#cells + 1] = { fn = def[2], char = char, acct = acct }
    end
end

BuildHalf(LEFT, 14)
BuildHalf(RIGHT, 14 + LABEL_W + COL_W * 2 + 14)

local note = UI.Text(panel, "GameFontDisableSmall")
note:SetPoint("BOTTOMLEFT", 14, 10)
note:SetText("Grey numbers are per-game averages.")

local function Fill(fs, s, fn)
    local text, color = fn(s)
    fs:SetText(text or "-")
    UI.SetColor(fs, color)
end

function UI:RefreshStats()
    panel.title:SetText(self.selectedBG or "All Battlegrounds")
    local charStats = ns.Stats:Get({ char = ns.charKey, bg = self.selectedBG })
    local acctStats = ns.Stats:Get({ bg = self.selectedBG })
    for _, c in ipairs(cells) do
        Fill(c.char, charStats, c.fn)
        Fill(c.acct, acctStats, c.fn)
    end
end
