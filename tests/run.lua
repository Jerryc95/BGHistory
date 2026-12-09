-- Offline tests for BGHistory. Loads the addon against a mocked WoW API.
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
function UnitName() return player.name end
function UnitClass() return "Warrior", player.class end
function UnitFactionGroup() return player.faction end
function UnitGUID() return "Player-1-ABC" end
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
-- UI and slash commands
---------------------------------------------------------------------------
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

for _, cmd in ipairs({ "debug", "debug on", "debug off", "help", "minimap", "minimap", "announce", "announce", "nonsense", "reset" }) do
    ok, err = pcall(SlashCmdList.BGHISTORY, cmd)
    check(ok, "/bgh " .. cmd .. ": " .. tostring(err))
end
eq(popups[1], "BGHISTORY_RESET", "reset asks for confirmation")
StaticPopupDialogs.BGHISTORY_RESET.OnAccept()
eq(#ns.db.matches, 0, "reset clears matches")
check(next(ns.db.legacy) == nil, "reset clears legacy")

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
