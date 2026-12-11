-- Offline tests for Warpath (folder name BGHistory). Loads the addon against a mocked WoW API.
-- Run from the repo root:  luajit tests/run.lua
-- Not listed in the TOC, so the game never loads it.

---------------------------------------------------------------------------
-- Tiny test framework
---------------------------------------------------------------------------
local passed, failed = 0, 0
local function check(cond, label)
    if cond then
        passed = passed + 1
    else
        failed = failed + 1
        print("FAIL: " .. label)
    end
end
local function eq(a, b, label)
    check(a == b, ("%s (expected %s, got %s)"):format(label, tostring(b), tostring(a)))
end

---------------------------------------------------------------------------
-- Mock WoW API
---------------------------------------------------------------------------
local chat = {}
local clock = 1765000000
local registered = {}
local allFrames = {}

local SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })
function issecretvalue(v) return v == SECRET end

local function noop() end
local Mock = {}
Mock.__index = function(t, k)
    local v = rawget(Mock, k)
    if v ~= nil then return v end
    return noop
end
function Mock.new(kind, name)
    local o = setmetatable({ kind = kind, shown = true, scripts = {}, text = nil, checked = false }, Mock)
    if name then _G[name] = o end
    allFrames[#allFrames + 1] = o
    return o
end
function Mock:RegisterEvent(e) registered[e] = self end
function Mock:UnregisterEvent(e) registered[e] = nil end
function Mock:SetScript(k, fn) self.scripts[k] = fn end
function Mock:GetScript(k) return self.scripts[k] end
function Mock:Show() if not self.shown then self.shown = true; if self.scripts.OnShow then self.scripts.OnShow(self) end end end
function Mock:Hide() self.shown = false end
function Mock:SetShown(v) if v then self:Show() else self:Hide() end end
function Mock:IsShown() return self.shown end
function Mock:SetText(t) self.text = t end
function Mock:GetText() return self.text end
function Mock:SetChecked(v) self.checked = v end
function Mock:GetChecked() return self.checked end
function Mock:GetWidth() return 140 end
function Mock:GetCenter() return 100, 100 end
function Mock:GetEffectiveScale() return 1 end
function Mock:CreateFontString() return Mock.new("FontString") end
function Mock:CreateTexture() return Mock.new("Texture") end
function Mock:SetScrollChild(c) self.child = c end
function Mock:SetTextColor(r, g, b) self.color = { r, g, b } end

function CreateFrame(kind, name) return Mock.new(kind, name) end
UIParent = Mock.new("Frame")
Minimap = Mock.new("Frame")
GameTooltip = Mock.new("GameTooltip")
GameTooltip_Hide = noop
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chat[#chat + 1] = m end }
UISpecialFrames = {}
tinsert = table.insert
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
StaticPopupDialogs = {}
local popups = {}
function StaticPopup_Show(name) popups[#popups + 1] = name end
YES, NO = "Yes", "No"
SlashCmdList = {}
date = os.date
function time() return clock end
function BreakUpLargeNumbers(n) return tostring(n) end
function GetCursorPosition() return 150, 100 end
function Ambiguate(name) return (name:gsub("%-.*$", "")) end

C_AddOns = { GetAddOnMetadata = function(_, field) return field == "Version" and "2.0.0" or nil end }
C_EventUtils = { IsEventValid = function() return true end }
C_GameRules = { GetActiveGameMode = function() return "forever" end }
WOW_PROJECT_ID = 1

local player = { name = "Ruinsaken", realm = "Stormrage", faction = "Horde", class = "WARRIOR" }
function UnitFullName() return player.name, player.realm end
local unitsRef
function UnitName(u)
    local e = unitsRef and unitsRef[u]
    if e then return e.name end
    return player.name
end
function UnitClass(u)
    local e = unitsRef and unitsRef[u]
    if e then return e.class, e.class end
    return "Warrior", player.class
end
function UnitFactionGroup() return player.faction end
function UnitGUID(u) return u == "pet" and "Pet-0-1" or "Player-1-ABC" end
function GetRealmName() return player.realm end
function GetBuildInfo() return "1.60.1", "99999", "Nov 4 2026", 16001 end

local instance = { name = "Orgrimmar", type = "none", id = 1 }
function GetInstanceInfo() return instance.name, instance.type, 0, "", 0, 0, false, instance.id end

local score = nil
local winnerNow = nil
local arenaFaction = nil
C_PvP = {
    GetScoreInfoByPlayerGuid = function() return score end,
    IsRatedBattleground = function() return false end,
    IsInBrawl = function() return false end,
    GetActiveMatchDuration = function() return 600 end,
}
function GetBattlefieldWinner() return winnerNow end
function GetBattlefieldArenaFaction() return arenaFaction end

local bgTypes = {
    { "Warsong Gulch" }, { "Arathi Basin" }, { "Alterac Valley" },
    { "Random Battleground", false, false, true },
    { "Darkspear Islands" },
}
function GetNumBattlegroundTypes() return #bgTypes end
function GetBattlegroundInfo(i)
    local b = bgTypes[i]
    return b[1], true, b[3] or false, b[4] or false
end

local function fire(event, ...)
    local f = registered[event]
    if f and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
end

local function lastChat() return chat[#chat] or "" end

-- Timers run when the test advances the clock.
local timers, now = {}, 1000
function GetTime() return now end
C_Timer = { After = function(delay, fn) timers[#timers + 1] = { at = now + delay, fn = fn } end }
local function advance(sec)
    local stop = now + sec
    while true do
        local due
        for i, t in ipairs(timers) do
            if t.at <= stop and (not due or t.at < timers[due].at) then due = i end
        end
        if not due then break end
        local t = table.remove(timers, due)
        clock = clock + math.floor(t.at - now)
        now = t.at
        t.fn()
    end
    now = stop
end

-- Kill and death data. units[token] = { name, class, enemy, dead }
local units, guidClass, board, recaps = {}, {}, {}, {}
unitsRef = units
local kbStat, recapNow, meterDeaths = "--", nil, nil
function UnitIsPlayer(u) return units[u] ~= nil end
function UnitCanAttack(_, u) return units[u] ~= nil and units[u].enemy ~= false end
function UnitIsDeadOrGhost(u) return units[u] ~= nil and units[u].dead == true end
function GetPlayerInfoByGUID(guid)
    if guidClass[guid] then return guidClass[guid], guidClass[guid], "Orc", "Orc", 2, "X", "" end
end
function GetStatistic(id) return id == 1491 and kbStat or nil end
function GetNumBattlefieldScores() return #board end
C_PvP.GetScoreInfo = function(i) return board[i] end
C_DeathRecap = { GetRecapEvents = function(id) if id then return recaps[id] end return recapNow end }
Enum = { DamageMeterType = { Deaths = 9 }, DamageMeterSessionType = { Current = 1, Overall = 0 } }
C_DamageMeter = { GetCombatSessionFromType = function() return meterDeaths end }
LOCALIZED_CLASS_NAMES_MALE = { MAGE = "Mage", ROGUE = "Rogue", WARRIOR = "Warrior", DRUID = "Druid" }
RAID_CLASS_COLORS = { MAGE = { r = 0.2, g = 0.8, b = 0.9 } }
function GetNumClasses() return 3 end
function GetClassInfo(i) local c = ({ "WARRIOR", "MAGE", "ROGUE" })[i] return LOCALIZED_CLASS_NAMES_MALE[c], c, i end

---------------------------------------------------------------------------
-- Load the addon in TOC order
---------------------------------------------------------------------------
local ns = {}
local files = {}
for line in io.lines("BGHistory.toc") do
    if not line:match("^##") and line:match("%S") then
        files[#files + 1] = (line:gsub("\\", "/"):gsub("%s+$", ""))
    end
end

-- v1 saved data for this (Horde) character: Alliance won 3, Horde won 5.
BGHistoryCharDB = {
    Warsong = { Horde = 5, Alliance = 3, killingBlows = 40, honorableKills = 200, deaths = 20 },
    ArathiBasin = { Horde = 0, Alliance = 0, killingBlows = 0, honorableKills = 0, deaths = 0 },
}
BGHistoryAccountDB = { Warsong = { Horde = 9, Alliance = 9 } }
BGHistoryDB = nil

for _, f in ipairs(files) do
    local chunk, err = loadfile(f)
    assert(chunk, err)
    chunk("BGHistory", ns)
end

check(registered.ADDON_LOADED ~= nil, "ADDON_LOADED registered at load")
fire("ADDON_LOADED", "SomeOtherAddon")
check(ns.db == nil, "ignores other addons' ADDON_LOADED")
fire("ADDON_LOADED", "BGHistory")
check(ns.db ~= nil, "db created")
ns.Print("hi")
check(lastChat():find("Warpath"), "chat uses the new name: " .. lastChat())
eq(SLASH_BGHISTORY3, "/warpath", "new slash command")
eq(SLASH_BGHISTORY2, "/bgh", "old slash command kept")
chat[#chat] = nil
eq(ns.charKey, "Ruinsaken-Stormrage", "character key")
check(registered.PVP_MATCH_COMPLETE ~= nil, "PVP_MATCH_COMPLETE registered")
check(registered.UPDATE_BATTLEFIELD_SCORE ~= nil, "fallback event registered")

---------------------------------------------------------------------------
-- Migration from v1
---------------------------------------------------------------------------
local leg = ns.db.legacy["Ruinsaken-Stormrage"]
check(leg ~= nil, "legacy data imported")
eq(leg["Warsong Gulch"].wins, 5, "Horde char: Horde wins become wins")
eq(leg["Warsong Gulch"].losses, 3, "Horde char: Alliance wins become losses")
eq(leg["Warsong Gulch"].killingBlows, 40, "legacy KB kept")
check(leg["Arathi Basin"] == nil, "empty legacy BGs skipped")
check(BGHistoryCharDB.migratedToV2, "migration flagged")
eq(BGHistoryAccountDB.Warsong.Horde, 9, "old account data left untouched")
check(lastChat():find("Imported 8 games"), "migration message: " .. lastChat())

-- Re-running init must not import twice.
ns.InitDB()
local s0 = ns.Stats:Get({ char = ns.charKey, bg = "Warsong Gulch" })
eq(s0.wins, 5, "no double import")

---------------------------------------------------------------------------
-- Recording matches
---------------------------------------------------------------------------
local function enterBG(name, id, kind)
    clock = clock + 1800
    instance.name, instance.type, instance.id = name, kind or "pvp", id
    fire("PLAYER_ENTERING_WORLD")
end
local function leave()
    instance.name, instance.type, instance.id = "Orgrimmar", "none", 1
    winnerNow = nil
    fire("PLAYER_ENTERING_WORLD")
end

-- 1. Normal win
enterBG("Warsong Gulch", 489)
fire("UPDATE_BATTLEFIELD_SCORE") -- mid-match, no winner yet
eq(#ns.db.matches, 0, "nothing recorded mid-match")
score = { killingBlows = 7, honorableKills = 30, deaths = 2, honorGained = 120, damageDone = 50000, healingDone = 1000, faction = 0 }
winnerNow = 0
fire("PVP_MATCH_COMPLETE", 0, 754)
eq(#ns.db.matches, 1, "win recorded")
local m = ns.db.matches[1]
eq(m.result, "win", "result win")
eq(m.bg, "Warsong Gulch", "bg name")
eq(m.kb, 7, "kb")
eq(m.dur, 754, "duration from event")
eq(m.faction, 0, "team from scoreboard")
eq(m.game, "forever", "game type")
check(lastChat():find("Win") and lastChat():find("6%-3"), "announce shows record incl. legacy: " .. lastChat())

-- Same match: fallback events and a /reload must not duplicate it.
fire("UPDATE_BATTLEFIELD_SCORE")
fire("UPDATE_BATTLEFIELD_STATUS")
fire("PVP_MATCH_COMPLETE", 0, 754)
fire("PLAYER_ENTERING_WORLD") -- /reload inside the finished BG
fire("UPDATE_BATTLEFIELD_SCORE")
eq(#ns.db.matches, 1, "no duplicates after reload")
leave()

-- 2. Loss, recorded through the fallback path only
enterBG("Arathi Basin", 529)
score = { killingBlows = 1, honorableKills = 10, deaths = 6, faction = 0 }
winnerNow = 1
fire("UPDATE_BATTLEFIELD_STATUS")
eq(#ns.db.matches, 2, "fallback recorded")
eq(ns.db.matches[2].result, "loss", "loss")
eq(ns.db.matches[2].dur, 600, "duration from C_PvP fallback")
leave()

-- 3. Secret scoreboard values (Midnight-era restrictions)
enterBG("Darkspear Islands", 3001)
score = { killingBlows = SECRET, honorableKills = SECRET, deaths = SECRET, faction = SECRET }
arenaFaction = 0
fire("PVP_MATCH_COMPLETE", 0, SECRET)
m = ns.db.matches[3]
eq(m.result, "win", "result still known when scoreboard is secret")
eq(m.kb, nil, "secret kb dropped")
eq(m.faction, 0, "team from GetBattlefieldArenaFaction")
eq(ns.Recorder.lastCapture.teamSource, "GetBattlefieldArenaFaction", "team source recorded")
eq(m.dur, 600, "secret duration replaced by fallback")
leave()
arenaFaction = nil

-- 4. Scoreboard API errors out entirely
C_PvP.GetScoreInfoByPlayerGuid = function() error("boom") end
enterBG("Warsong Gulch", 489)
fire("PVP_MATCH_COMPLETE", 1, 900)
eq(ns.db.matches[4].result, "loss", "team falls back to UnitFactionGroup")
eq(ns.Recorder.lastCapture.scoreSource, "none", "no scoreboard source")
leave()
C_PvP.GetScoreInfoByPlayerGuid = function() return score end

-- 5. Arenas are ignored
enterBG("Nagrand Arena", 1505, "arena")
fire("PVP_MATCH_COMPLETE", 0, 300)
eq(#ns.db.matches, 4, "arena not recorded")
leave()

-- 6. Draw, and Wintergrasp alias
enterBG("Wintergrasp", 2118)
score = { faction = 0 }
fire("PVP_MATCH_COMPLETE", 255, 1500)
eq(ns.db.matches[5].result, "draw", "draw")
eq(ns.db.matches[5].bg, "Battle for Wintergrasp", "Wintergrasp normalized")
leave()

-- 7. Mercenary: Horde character playing for the Alliance team
enterBG("Warsong Gulch", 489)
score = { killingBlows = 3, honorableKills = 12, deaths = 1, faction = 1 }
fire("PVP_MATCH_COMPLETE", 1, 700)
eq(ns.db.matches[6].result, "win", "mercenary win")
eq(ns.db.matches[6].faction, 1, "mercenary side")
leave()

-- 8. Another character on the account
player.name, player.faction = "Alt", "Alliance"
BGHistoryCharDB = nil
ns.InitDB()
eq(ns.charKey, "Alt-Stormrage", "switched character")
enterBG("Warsong Gulch", 489)
score = { killingBlows = 2, honorableKills = 5, deaths = 3, faction = 1 }
fire("PVP_MATCH_COMPLETE", 0, 800)
eq(ns.db.matches[7].result, "loss", "alt loss")
leave()

---------------------------------------------------------------------------
-- Stats
---------------------------------------------------------------------------
local main = ns.Stats:Get({ char = "Ruinsaken-Stormrage" })
-- matches: win, loss, win, loss, draw, win  + legacy 5-3
eq(main.wins, 3 + 5, "char wins")
eq(main.losses, 2 + 3, "char losses")
eq(main.draws, 1, "char draws")
eq(main.streak, 1, "current streak after draw then win")
eq(main.bestStreak, 1, "best streak")
eq(main.factionGames[1], 1, "games as Alliance")
eq(main.factionWins[0], 2, "wins as Horde")

local wsg = ns.Stats:Get({ char = "Ruinsaken-Stormrage", bg = "Warsong Gulch" })
eq(wsg.wins, 2 + 5, "WSG wins")
eq(wsg.losses, 1 + 3, "WSG losses")
eq(wsg.kb, 7 + 3 + 40, "WSG KB (scoreboard-less game adds nothing)")

local acct = ns.Stats:Get({})
eq(acct.losses, 2 + 3 + 1, "account includes alt")

local recent = ns.Stats:Recent({}, 3)
eq(#recent, 3, "recent limit")
eq(recent[1].char, "Alt-Stormrage", "recent newest first")

local list = ns.Stats:Battlegrounds()
eq(list[1], "Warsong Gulch", "client BGs first")
eq(list[4], "Darkspear Islands", "random BG skipped")
eq(list[5], "Battle for Wintergrasp", "recorded extras appended")

-- Streak bookkeeping on synthetic data
local saved = ns.db.matches
ns.db.matches = {
    { char = "x", bg = "a", result = "win" }, { char = "x", bg = "a", result = "win" },
    { char = "x", bg = "a", result = "win" }, { char = "x", bg = "a", result = "loss" },
    { char = "x", bg = "a", result = "loss" },
}
local st = ns.Stats:Get({ char = "x" })
eq(st.bestStreak, 3, "best streak 3")
eq(st.streak, -2, "losing streak 2")
eq(ns.FormatDuration(3725), "1:02:05", "duration h:mm:ss")
eq(ns.FormatDuration(65), "1:05", "duration m:ss")
ns.db.matches = saved

---------------------------------------------------------------------------
-- Versus: kills and deaths by class
---------------------------------------------------------------------------
player.name, player.faction, player.class = "Frosty", "Horde", "MAGE"
score = { faction = 0 }
ns.InitDB()
wipe(ns.db.versus)
wipe(timers)
leave()
local ME = "Player-1-ABC"
local function vs(scope, class, bg)
    local rows = ns.Stats:Versus({ scope = scope, class = class, bg = bg })
    return rows
end
local function cell(rows, class, key) return rows[class] and rows[class][key] or 0 end

-- World kills
guidClass = guidClass or {}
guidClass["Player-9-ROG"], guidClass["Player-9-MAG"] = "ROGUE", "MAGE"
fire("PARTY_KILL", ME, "Player-9-ROG")
eq(cell(vs("world"), "ROGUE", "k"), 1, "world kill counted")
fire("PARTY_KILL", "Pet-0-1", "Player-9-MAG")
eq(cell(vs("world"), "MAGE", "k"), 1, "pet's kill counted")
fire("PARTY_KILL", "Player-5-FRIEND", "Player-9-ROG")
fire("PARTY_KILL", ME, "Creature-0-1")
fire("PARTY_KILL", SECRET, SECRET)
eq(cell(vs("world"), "ROGUE", "k"), 1, "teammate, NPC and hidden world kills ignored")
eq(next(vs("bg")), nil, "world kills are not battleground kills")
fire("PARTY_KILL", ME, "Player-9-LATE")
guidClass["Player-9-LATE"] = "DRUID"
advance(1.5)
eq(cell(vs("world"), "DRUID", "k"), 1, "class learned on a retry")
fire("PARTY_KILL", ME, "Player-9-NEVER")
advance(10)
eq(cell(vs("world"), ns.UNKNOWN_CLASS, "k"), 1, "never-known class counted as unknown")

-- World deaths
recapNow = { { timestamp = clock, sourceGUID = "Player-9-ROG", sourceName = "Stabby" } }
fire("PLAYER_DEAD")
fire("PLAYER_DEAD")
advance(20)
eq(cell(vs("world"), "ROGUE", "d"), 1, "world death counted once")
recapNow = { { timestamp = clock, sourceGUID = "Creature-0-7", sourceName = "Hogger" } }
fire("PLAYER_DEAD")
advance(20)
eq(cell(vs("world"), "ROGUE", "d"), 1, "killed by a creature: not PvP")
recapNow = { { timestamp = clock, event = "ENVIRONMENTAL_DAMAGE" }, { timestamp = clock, sourceGUID = "Player-9-MAG" } }
fire("PLAYER_DEAD")
advance(20)
eq(cell(vs("world"), "MAGE", "d"), 1, "fell after a mage hit us: the mage gets it")
recapNow = { { timestamp = clock - 500, sourceGUID = "Player-9-ROG" } }
fire("PLAYER_DEAD")
advance(20)
eq(cell(vs("world"), "ROGUE", "d"), 1, "stale recap not used")
units.target = { name = "Nemesis", class = "DRUID" }
fire("PLAYER_TARGET_CHANGED")
units.target = nil
recapNow = { { timestamp = clock, sourceName = "Nemesis" } }
fire("PLAYER_DEAD")
advance(20)
eq(cell(vs("world"), "DRUID", "d"), 1, "name-only recap matched to a player seen earlier")

-- Battleground kills, where the game hides both sides
local WSG = "Warsong Gulch"
kbStat = "40"
enterBG(WSG, 489)
units.target = { name = "Pyro", class = "MAGE" }
kbStat = "41"
fire("PARTY_KILL", SECRET, SECRET)
units.nameplate1 = { name = "Other", class = "ROGUE", dead = true }
fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
units.nameplate2 = { name = "Pyro", class = "MAGE", dead = true }
fire("NAME_PLATE_UNIT_REMOVED", "nameplate2")
advance(2)
eq(cell(vs("bg"), "MAGE", "k"), 1, "hidden kill goes to our target")
eq(cell(vs("bg"), "ROGUE", "k"), 0, "not to someone else who died")
fire("PARTY_KILL", SECRET, SECRET) -- statistic didn't move: a teammate's
fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
advance(2)
eq(cell(vs("bg"), "ROGUE", "k"), 0, "teammate's hidden kill ignored")
units.target = { name = "Sneak", class = "ROGUE", dead = true }
kbStat = "42"
fire("PARTY_KILL", SECRET, SECRET)
advance(2)
eq(cell(vs("bg"), "ROGUE", "k"), 1, "nameplates off: dead target counts")
units.target = nil
kbStat = "43"
fire("PARTY_KILL", SECRET, SECRET)
units.nameplate3 = { name = "Walker", class = "WARRIOR" }
fire("NAME_PLATE_UNIT_REMOVED", "nameplate3")
advance(2)
eq(cell(vs("bg"), "WARRIOR", "k"), 0, "a living player leaving view is not a victim")

-- Battleground deaths: hidden at first, then readable through the damage meter
recapNow = { { timestamp = clock, sourceGUID = SECRET, sourceName = SECRET } }
board = board or {}
board[1] = { name = "Frosty", classToken = "MAGE" }
board[2] = { name = "Backstab-Realm", classToken = "ROGUE" }
fire("PLAYER_DEAD")
advance(2)
eq(cell(vs("bg"), "ROGUE", "d"), 0, "hidden recap: nothing yet")
recaps[77] = { { timestamp = clock, sourceName = "Backstab" } }
meterDeaths = { durationSeconds = 100, combatSources = {
    { isLocalPlayer = false, deathRecapID = 78, deathTimeSeconds = 99 },
    { isLocalPlayer = true, deathRecapID = 77, deathTimeSeconds = 95 },
} }
advance(20)
eq(cell(vs("bg"), "ROGUE", "d"), 1, "killer found through the damage meter and scoreboard")
fire("PLAYER_DEAD") -- the meter still only knows the last death
advance(20)
eq(cell(vs("bg"), "ROGUE", "d"), 1, "a recap is never used twice")
meterDeaths = SECRET
C_DeathRecap.GetRecapEvents = function() error("boom") end
fire("PLAYER_DEAD")
advance(20)
eq(cell(vs("bg"), "ROGUE", "d"), 1, "recap errors are harmless")
meterDeaths = nil
C_DeathRecap.GetRecapEvents = function(id) if id then return recaps[id] end return recapNow end

-- End of match: the scoreboard says 5 KB and 3 deaths; we identified 2 and 1.
score = { killingBlows = 5, honorableKills = 9, deaths = 3, faction = 0 }
fire("PVP_MATCH_COMPLETE", 0, 600)
leave()
advance(20)
eq(cell(vs("bg"), ns.UNKNOWN_CLASS, "k"), 3, "unidentified kills")
eq(cell(vs("bg"), ns.UNKNOWN_CLASS, "d"), 2, "unidentified deaths")
eq(cell(vs("bg", nil, WSG), "MAGE", "k"), 1, "filter by battleground")
eq(next(vs("bg", nil, "Arathi Basin")), nil, "other battleground empty")

-- A match we only saw part of (reload) is not reconciled.
enterBG("Arathi Basin", 529)
fire("PLAYER_ENTERING_WORLD", false, true)
fire("PVP_MATCH_COMPLETE", 0, 600)
advance(20)
eq(next(vs("bg", nil, "Arathi Basin")), nil, "reloaded match not reconciled")
leave()

-- Arenas and dungeons don't count.
enterBG("Nagrand Arena", 1505, "arena")
fire("PARTY_KILL", ME, "Player-9-ROG")
eq(cell(vs("all"), "ROGUE", "k"), 2, "arena kill ignored")
leave()

-- By the class you play
player.name, player.class = "Grunt", "WARRIOR"
ns.InitDB()
fire("PARTY_KILL", ME, "Player-9-ROG")
eq(cell(vs("all"), "ROGUE", "k"), 3, "overall vs. rogue")
eq(cell(vs("all", "MAGE"), "ROGUE", "k"), 2, "mage vs. rogue")
eq(cell(vs("all", "WARRIOR"), "ROGUE", "k"), 1, "warrior vs. rogue")
player.name, player.class = "Frosty", "MAGE"
ns.InitDB()

---------------------------------------------------------------------------
-- UI and slash commands
---------------------------------------------------------------------------
player.name, player.faction, player.class = "Alt", "Alliance", "WARRIOR"
ns.InitDB()
local frame = _G.BGHistoryFrame
check(frame ~= nil, "main frame exists")
frame.shown = false
local ok, err = pcall(SlashCmdList.BGHISTORY, "")
check(ok, "toggle opens window without error: " .. tostring(err))
check(frame:IsShown(), "window shown")
ok, err = pcall(ns.UI.SelectBG, ns.UI, "Warsong Gulch")
check(ok, "select BG refresh: " .. tostring(err))
eq(ns.UI.statsPanel.title:GetText(), "Warsong Gulch", "stats title follows selection")

-- Find a match-list row showing the alt's loss.
local foundRow = false
for _, o in ipairs(allFrames) do
    if rawget(o, "match") and rawget(o, "cols") and o.cols.result:GetText() == "Loss" and o.cols.char:GetText() == "Alt" then foundRow = true end
end
check(foundRow, "match list row rendered for current character")

ns.UI.allCharacters = true
ok, err = pcall(ns.UI.Refresh, ns.UI)
check(ok, "account-wide refresh: " .. tostring(err))
ok, err = pcall(ns.UI.SelectBG, ns.UI, nil)
check(ok, "all-BG refresh: " .. tostring(err))

-- Versus view
player.name, player.class = "Frosty", "MAGE"
ns.InitDB()
ok, err = pcall(SlashCmdList.BGHISTORY, "vs")
check(ok, "/bgh vs: " .. tostring(err))
check(ns.UI.versusPanel:IsShown() and not ns.UI.statsPanel:IsShown(), "versus view replaces the matches view")
local function versusRow(name)
    for _, r in ipairs(ns.UI.versusPanel.rows) do
        if r:IsShown() and r.name:GetText() == name then return r end
    end
end
ns.UI:SelectScope("all")
eq(ns.UI.versusPanel.title:GetText(), "Vs. class: All PvP", "versus title")
local rogue = versusRow("Rogue")
eq(rogue and rogue.groups[1].k:GetText(), "2", "row: mage kills on rogues")
eq(rogue and rogue.groups[2].k:GetText(), "3", "row: overall kills on rogues")
eq(rogue and rogue.groups[2].ratio:GetText(), "1.50", "row: K/D")
check(versusRow("Warrior") ~= nil, "classes without data still listed")
check(versusRow("Not identified") ~= nil, "unidentified row shown")
eq(versusRow("Total") and versusRow("Total").groups[1].d:GetText(), "6", "total deaths")
ns.UI:SelectScope("world")
eq(versusRow("Rogue").groups[1].k:GetText(), "1", "world only")
ok, err = pcall(ns.UI.SelectBG, ns.UI, "Warsong Gulch")
check(ok and ns.UI.versusPanel.title:GetText() == "Vs. class: Warsong Gulch", "versus for one battleground: " .. tostring(err))
for _, o in ipairs(allFrames) do
    if rawget(o, "scope") and o.scripts.OnEnter then
        ok, err = pcall(o.scripts.OnEnter, o)
        if not ok then check(false, "list tooltip: " .. tostring(err)) break end
    end
end
ns.UI:SelectScope("world")
ok, err = pcall(ns.UI.SetView, ns.UI, "matches")
check(ok and ns.UI.statsPanel:IsShown() and not ns.UI.versusPanel:IsShown(), "back to matches: " .. tostring(err))
eq(ns.UI.statsPanel.title:GetText(), "All Battlegrounds", "matches view never shows world PvP")

for _, cmd in ipairs({ "debug", "debug on", "debug off", "help", "minimap", "minimap", "announce", "announce", "nonsense", "reset" }) do
    ok, err = pcall(SlashCmdList.BGHISTORY, cmd)
    check(ok, "/bgh " .. cmd .. ": " .. tostring(err))
end
eq(popups[1], "BGHISTORY_RESET", "reset asks for confirmation")
StaticPopupDialogs.BGHISTORY_RESET.OnAccept()
eq(#ns.db.matches, 0, "reset clears matches")
check(next(ns.db.legacy) == nil, "reset clears legacy")
check(next(ns.db.versus) == nil, "reset clears versus")

ok, err = pcall(BGHistory_OnAddonCompartmentClick)
check(ok, "addon compartment click: " .. tostring(err))

-- Minimap drag and tooltip
local mb = _G.BGHistoryMinimapButton
ok, err = pcall(function()
    mb.scripts.OnDragStart(mb)
    mb.scripts.OnUpdate(mb)
    mb.scripts.OnDragStop(mb)
    mb.scripts.OnEnter(mb)
end)
check(ok, "minimap drag/tooltip: " .. tostring(err))
eq(math.floor(ns.db.settings.minimapAngle + 0.5), 0, "drag sets angle")

---------------------------------------------------------------------------
print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
