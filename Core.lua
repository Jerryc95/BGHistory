-- Warpath core: namespace, saved data, migration, events and slash commands.
--
-- The addon used to be called BGHistory. The folder, saved variables and frame
-- names keep that name: the game stores saved data by folder name, so renaming
-- it would disconnect everyone's history.
local ADDON_NAME, ns = ...

ns.name = ADDON_NAME
ns.title = "Warpath" -- the name players see
ns.version = (C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata)(ADDON_NAME, "Version") or "dev"

local DB_VERSION = 2
local MAX_MATCHES = 5000

ns.FACTION = { HORDE = 0, ALLIANCE = 1 }
ns.FACTION_NAME = { [0] = "Horde", [1] = "Alliance" }
ns.FACTION_COLOR = {
    [0] = { 0.86, 0.20, 0.20 }, -- Horde
    [1] = { 0.20, 0.52, 1.00 }, -- Alliance
}

-- Old saved-variable keys (v1) mapped to the battleground names the game uses.
ns.LEGACY_KEYS = {
    Warsong = "Warsong Gulch",
    ArathiBasin = "Arathi Basin",
    AlteracValley = "Alterac Valley",
    EyeOfTheStorm = "Eye of the Storm",
    IsleOfConquest = "Isle of Conquest",
    BattleForGilneas = "The Battle for Gilneas",
    BattleForWintergrasp = "Battle for Wintergrasp",
    Ashran = "Ashran",
    TwinPeaks = "Twin Peaks",
    SilvershardMines = "Silvershard Mines",
    TempleOfKotmogu = "Temple of Kotmogu",
    SeethingShore = "Seething Shore",
    DeepwindGorge = "Deepwind Gorge",
}

---------------------------------------------------------------------------
-- Utilities
---------------------------------------------------------------------------

function ns.Print(msg, ...)
    local text = select("#", ...) > 0 and msg:format(...) or msg
    DEFAULT_CHAT_FRAME:AddMessage("|cff33aaff" .. ns.title .. "|r: " .. text)
end

-- Some clients (Midnight-era rules, which Forever inherits) can hand addons
-- "secret" values they may not read. Treat those, and anything that is not a
-- plain number, as missing.
function ns.Number(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    if type(v) ~= "number" then return nil end
    return v
end

function ns.String(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    if type(v) ~= "string" or v == "" then return nil end
    return v
end

function ns.CharacterKey()
    local name, realm = UnitFullName("player")
    realm = realm or GetNormalizedRealmName and GetNormalizedRealmName() or GetRealmName() or "?"
    return (name or UnitName("player") or "?") .. "-" .. realm
end

-- Retail, Forever, etc. Each flavor keeps its own saved variables on disk,
-- but recording it lets the data say where it came from.
function ns.GameType()
    if C_GameRules and C_GameRules.GetActiveGameMode then
        local ok, mode = pcall(C_GameRules.GetActiveGameMode)
        if ok and mode ~= nil then return tostring(mode) end
    end
    return tostring(WOW_PROJECT_ID or "?")
end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------

local function Defaults(db)
    db.version = db.version or DB_VERSION
    db.matches = db.matches or {}
    db.legacy = db.legacy or {}            -- [charKey][bgName] = totals from v1
    db.characters = db.characters or {}    -- [charKey] = { class, faction }
    db.versus = db.versus or {}            -- [charKey][battleground or ns.WORLD][enemy class] = { k, d }
    db.settings = db.settings or {}
    local s = db.settings
    if s.announce == nil then s.announce = true end
    if s.minimap == nil then s.minimap = true end
    s.minimapAngle = s.minimapAngle or 200
    if s.debug == nil then s.debug = false end
    return db
end

-- v1 stored running totals per battleground: which faction won, plus KB/HK/deaths.
-- Convert this character's totals into wins/losses using the faction it plays.
-- The old account-wide table is left untouched on disk so nothing is destroyed.
local function MigrateCharacter(db, charKey)
    local old = BGHistoryCharDB
    if type(old) ~= "table" or old.migratedToV2 then return end

    local faction = UnitFactionGroup("player")
    local imported = 0
    local legacy = {}
    for key, bgName in pairs(ns.LEGACY_KEYS) do
        local t = old[key]
        if type(t) == "table" then
            local a, h = tonumber(t.Alliance) or 0, tonumber(t.Horde) or 0
            local wins, losses
            if faction == "Horde" then wins, losses = h, a else wins, losses = a, h end
            local entry = {
                wins = wins, losses = losses,
                killingBlows = tonumber(t.killingBlows) or 0,
                honorableKills = tonumber(t.honorableKills) or 0,
                deaths = tonumber(t.deaths) or 0,
            }
            if entry.wins + entry.losses + entry.killingBlows + entry.honorableKills + entry.deaths > 0 then
                legacy[bgName] = entry
                imported = imported + entry.wins + entry.losses
            end
        end
    end

    if next(legacy) then
        db.legacy[charKey] = legacy
        ns.Print("Imported %d games from the old version for this character.", imported)
    end
    old.migratedToV2 = true
end

function ns.InitDB()
    BGHistoryDB = Defaults(type(BGHistoryDB) == "table" and BGHistoryDB or {})
    ns.db = BGHistoryDB
    ns.charKey = ns.CharacterKey()

    local _, classFile = UnitClass("player")
    ns.db.characters[ns.charKey] = {
        class = classFile,
        faction = UnitFactionGroup("player"),
    }

    if type(BGHistoryCharDB) ~= "table" then BGHistoryCharDB = {} end
    MigrateCharacter(ns.db, ns.charKey)
end

function ns.AddMatch(match)
    local matches = ns.db.matches
    matches[#matches + 1] = match
    while #matches > MAX_MATCHES do
        table.remove(matches, 1)
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local frame = CreateFrame("Frame")
ns.eventFrame = frame
ns.handlers = {}

local function IsValidEvent(event)
    if C_EventUtils and C_EventUtils.IsEventValid then
        return C_EventUtils.IsEventValid(event)
    end
    return true
end

-- Register an event if this client knows it. Returns true when registered.
function ns.On(event, fn)
    if not IsValidEvent(event) then return false end
    local ok = pcall(frame.RegisterEvent, frame, event)
    if ok then
        ns.handlers[event] = ns.handlers[event] or {}
        table.insert(ns.handlers[event], fn)
    end
    return ok
end

frame:SetScript("OnEvent", function(_, event, ...)
    for _, fn in ipairs(ns.handlers[event] or {}) do fn(...) end
end)

ns.On("ADDON_LOADED", function(name)
    if name ~= ADDON_NAME then return end
    frame:UnregisterEvent("ADDON_LOADED")
    ns.InitDB()
    if ns.Recorder then ns.Recorder:Init() end
    if ns.Versus then ns.Versus:Init() end
    if ns.UI and ns.UI.InitMinimapButton then ns.UI:InitMinimapButton() end
end)

---------------------------------------------------------------------------
-- Slash commands and addon compartment
---------------------------------------------------------------------------

local function ToggleWindow()
    if ns.UI and ns.UI.Toggle then ns.UI:Toggle() end
end

-- Called from the TOC's AddonCompartmentFunc (the addons button by the minimap).
function BGHistory_OnAddonCompartmentClick()
    ToggleWindow()
end

StaticPopupDialogs["BGHISTORY_RESET"] = {
    text = "Delete all " .. ns.title .. " data on this account?\n\nThis can't be undone.",
    button1 = YES,
    button2 = NO,
    OnAccept = function()
        wipe(ns.db.matches)
        wipe(ns.db.legacy)
        wipe(ns.db.versus)
        ns.Print("All match data deleted.")
        if ns.UI and ns.UI.Refresh then ns.UI:Refresh() end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local commands = {
    [""] = ToggleWindow,
    show = ToggleWindow,
    vs = function()
        if ns.UI and ns.UI.ShowView then ns.UI:ShowView("versus") end
    end,
    minimap = function()
        ns.db.settings.minimap = not ns.db.settings.minimap
        if ns.UI and ns.UI.UpdateMinimapButton then ns.UI:UpdateMinimapButton() end
        ns.Print("Minimap button %s.", ns.db.settings.minimap and "shown" or "hidden")
    end,
    announce = function()
        ns.db.settings.announce = not ns.db.settings.announce
        ns.Print("End-of-match summary in chat %s.", ns.db.settings.announce and "on" or "off")
    end,
    debug = function(arg)
        if arg == "on" or arg == "off" then
            ns.db.settings.debug = (arg == "on")
            ns.Print("Debug output at the end of each match %s.", arg)
        else
            ns.Recorder:PrintDebug()
        end
    end,
    reset = function() StaticPopup_Show("BGHISTORY_RESET") end,
    help = function()
        ns.Print("v%s commands:", ns.version)
        ns.Print("  /warpath or /bgh  - open or close the window")
        ns.Print("  /bgh vs  - open the window on your record against each class")
        ns.Print("  /bgh minimap  - show or hide the minimap button")
        ns.Print("  /bgh announce  - toggle the chat summary after each match")
        ns.Print("  /bgh debug  - show what the game reported for the last match")
        ns.Print("  /bgh debug on|off  - print that automatically after every match")
        ns.Print("  /bgh reset  - delete all recorded data")
    end,
}

SLASH_BGHISTORY1 = "/bghistory"
SLASH_BGHISTORY2 = "/bgh"
SLASH_BGHISTORY3 = "/warpath"
SlashCmdList.BGHISTORY = function(msg)
    local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    local fn = commands[cmd] or commands.help
    fn(arg)
end
