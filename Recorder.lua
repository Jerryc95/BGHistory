-- Captures the result of each battleground when it ends.
--
-- Retail and Forever both fire PVP_MATCH_COMPLETE. As a fallback (older or
-- changed clients) we also watch for GetBattlefieldWinner() to become set.
-- Whichever fires first records the match; the other is ignored.
local _, ns = ...

local Recorder = {}
ns.Recorder = Recorder

local recordedThisInstance = false
local DUPLICATE_WINDOW = 180 -- seconds; guards against a /reload after the match ends

-- Battlegrounds whose instance name differs from their queue name.
local BG_ALIASES = {
    ["Wintergrasp"] = "Battle for Wintergrasp",
}

function ns.NormalizeBG(name)
    return BG_ALIASES[name] or name
end

local function InBattleground()
    local name, instanceType, _, _, _, _, _, instanceID = GetInstanceInfo()
    local isBG = instanceType == "pvp"
    if not isBG and C_PvP and C_PvP.IsBattleground then
        local ok, res = pcall(C_PvP.IsBattleground)
        isBG = ok and res == true
    end
    return isBG, ns.String(name), ns.Number(instanceID), instanceType
end
ns.InBattleground = InBattleground

local function SafeCall(fn, ...)
    if not fn then return nil end
    local ok, a = pcall(fn, ...)
    if ok then return a end
    return nil
end

-- Read the player's own scoreboard line. Returns a table (fields may be nil)
-- plus the name of the API that answered.
local function ReadScore()
    if C_PvP and C_PvP.GetScoreInfoByPlayerGuid then
        local ok, s = pcall(C_PvP.GetScoreInfoByPlayerGuid, UnitGUID("player"))
        if ok and type(s) == "table" then
            local ok2, out = pcall(function()
                return {
                    kb = ns.Number(s.killingBlows),
                    hk = ns.Number(s.honorableKills),
                    deaths = ns.Number(s.deaths),
                    honor = ns.Number(s.honorGained),
                    dmg = ns.Number(s.damageDone),
                    heal = ns.Number(s.healingDone),
                    faction = ns.Number(s.faction),
                }
            end)
            if ok2 then return out, "C_PvP.GetScoreInfoByPlayerGuid" end
        end
    end

    -- Older API. Only the first six returns are the same across game flavors.
    if GetNumBattlefieldScores and GetBattlefieldScore then
        local me = UnitName("player")
        local count = ns.Number(SafeCall(GetNumBattlefieldScores)) or 0
        for i = 1, count do
            local ok, name, kb, hk, deaths, honor, faction = pcall(GetBattlefieldScore, i)
            name = ok and ns.String(name)
            if name and Ambiguate(name, "none") == me then
                return {
                    kb = ns.Number(kb),
                    hk = ns.Number(hk),
                    deaths = ns.Number(deaths),
                    honor = ns.Number(honor),
                    faction = ns.Number(faction),
                }, "GetBattlefieldScore"
            end
        end
    end

    return {}, "none"
end

local function MyTeam(score)
    if score.faction == 0 or score.faction == 1 then return score.faction, "scoreboard" end
    local f = ns.Number(SafeCall(GetBattlefieldArenaFaction))
    if f == 0 or f == 1 then return f, "GetBattlefieldArenaFaction" end
    local group = UnitFactionGroup("player")
    if group == "Horde" then return 0, "UnitFactionGroup" end
    if group == "Alliance" then return 1, "UnitFactionGroup" end
    return nil, "none"
end

local function IsDuplicate(bg)
    local last = ns.db.lastRecorded
    return last and last.bg == bg and last.char == ns.charKey and (time() - last.t) < DUPLICATE_WINDOW
end

function Recorder:Record(winner, duration, source)
    if recordedThisInstance or not ns.db then return end

    local isBG, instanceName, instanceID, instanceType = InBattleground()
    if not isBG then return end

    local bg = ns.NormalizeBG(instanceName or "Unknown Battleground")
    if IsDuplicate(bg) then
        recordedThisInstance = true
        return
    end

    winner = ns.Number(winner)
    if winner == nil then winner = ns.Number(SafeCall(GetBattlefieldWinner)) end

    local score, scoreSource = ReadScore()
    local team, teamSource = MyTeam(score)

    local result
    if winner == nil or team == nil then
        result = "unknown"
    elseif winner ~= 0 and winner ~= 1 then
        result = "draw"
    elseif winner == team then
        result = "win"
    else
        result = "loss"
    end

    duration = ns.Number(duration)
    if not duration and C_PvP and C_PvP.GetActiveMatchDuration then
        duration = ns.Number(SafeCall(C_PvP.GetActiveMatchDuration))
    end
    if not duration and GetBattlefieldInstanceRunTime then
        local ms = ns.Number(SafeCall(GetBattlefieldInstanceRunTime))
        duration = ms and math.floor(ms / 1000) or nil
    end

    local match = {
        t = time(),
        bg = bg,
        map = instanceID,
        char = ns.charKey,
        faction = team,
        result = result,
        kb = score.kb,
        hk = score.hk,
        deaths = score.deaths,
        honor = score.honor,
        dmg = score.dmg,
        heal = score.heal,
        dur = duration,
        rated = C_PvP and SafeCall(C_PvP.IsRatedBattleground) == true or nil,
        brawl = C_PvP and SafeCall(C_PvP.IsInBrawl) == true or nil,
        game = ns.GameType(),
    }

    recordedThisInstance = true
    ns.db.lastRecorded = { bg = bg, char = ns.charKey, t = match.t }
    ns.AddMatch(match)
    if ns.Versus then ns.Versus:MatchEnded(match) end

    self.lastCapture = {
        source = source,
        instanceName = instanceName,
        instanceType = instanceType,
        instanceID = instanceID,
        winner = winner,
        team = team,
        teamSource = teamSource,
        scoreSource = scoreSource,
        match = match,
    }

    if ns.db.settings.announce then self:Announce(match) end
    if ns.db.settings.debug then self:PrintDebug() end
    if ns.UI and ns.UI.Refresh then ns.UI:Refresh() end
end

local RESULT_TEXT = {
    win = "|cff33dd33Win|r",
    loss = "|cffdd3333Loss|r",
    draw = "|cffddddddDraw|r",
    unknown = "|cffaaaaaaResult unknown|r",
}

function Recorder:Announce(m)
    local parts = {}
    if m.kb then parts[#parts + 1] = m.kb .. " KB" end
    if m.hk then parts[#parts + 1] = m.hk .. " HK" end
    if m.deaths then parts[#parts + 1] = m.deaths .. " deaths" end
    local s = ns.Stats:Get({ char = ns.charKey, bg = m.bg })
    ns.Print("%s in %s%s. %s%s",
        RESULT_TEXT[m.result],
        m.bg,
        m.dur and (" (" .. ns.FormatDuration(m.dur) .. ")") or "",
        #parts > 0 and (table.concat(parts, ", ") .. ". ") or "",
        ("Your record here: %d-%d."):format(s.wins, s.losses))
end

function Recorder:PrintDebug()
    local version, build, _, interface = GetBuildInfo()
    ns.Print("Client %s (%s), interface %s, game type %s.", tostring(version), tostring(build), tostring(interface), ns.GameType())

    local events = {}
    for event in pairs(ns.handlers) do events[#events + 1] = event end
    table.sort(events)
    ns.Print("Listening to: %s", table.concat(events, ", "))
    if ns.Versus then ns.Versus:PrintDebug() end

    local c = self.lastCapture
    if not c then
        ns.Print("No match captured since login. Finish a battleground, then run /bgh debug again.")
        return
    end
    local m = c.match
    ns.Print("Last match via %s: %s (type %s, id %s).", c.source, tostring(c.instanceName), tostring(c.instanceType), tostring(c.instanceID))
    ns.Print("  winner=%s, your team=%s (from %s), result=%s", tostring(c.winner), tostring(c.team), c.teamSource, m.result)
    ns.Print("  scoreboard from %s: kb=%s hk=%s deaths=%s honor=%s dmg=%s heal=%s",
        c.scoreSource, tostring(m.kb), tostring(m.hk), tostring(m.deaths), tostring(m.honor), tostring(m.dmg), tostring(m.heal))
    ns.Print("  duration=%s rated=%s brawl=%s", tostring(m.dur), tostring(m.rated), tostring(m.brawl))
    ns.Print("  Values shown as nil were hidden by the game or not available.")
end

function Recorder:Init()
    ns.On("PLAYER_ENTERING_WORLD", function() recordedThisInstance = false end)

    ns.On("PVP_MATCH_COMPLETE", function(winner, duration)
        Recorder:Record(winner, duration, "PVP_MATCH_COMPLETE")
    end)

    local function CheckWinner(event)
        if recordedThisInstance then return end
        local w = ns.Number(SafeCall(GetBattlefieldWinner))
        if w ~= nil then Recorder:Record(w, nil, event) end
    end
    ns.On("UPDATE_BATTLEFIELD_STATUS", function() CheckWinner("UPDATE_BATTLEFIELD_STATUS") end)
    ns.On("UPDATE_BATTLEFIELD_SCORE", function() CheckWinner("UPDATE_BATTLEFIELD_SCORE") end)
end
