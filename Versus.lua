-- Counts your killing blows on, and deaths to, each enemy class, in
-- battlegrounds and in the open world.
--
-- Addons can no longer read the combat log, so this works from what is left:
--
--   World kills: PARTY_KILL names the killer and the victim.
--   Battleground kills: PARTY_KILL fires with both hidden. The "Battleground
--     Killing Blows" statistic goes up only when the kill was ours, and the
--     victim is the enemy player who died at that moment: our target, or one
--     whose nameplate just went away dead.
--   Deaths: the death recap names the killer. In battlegrounds it is hidden at
--     first, so we ask again for a few seconds, also by way of the built-in
--     damage meter, which knows the id of our latest recap.
--
-- What can't be matched to a class in a battleground is counted as UNKNOWN
-- when the match ends, by comparing with the final scoreboard.
local _, ns = ...

local Versus = {}
ns.Versus = Versus

ns.WORLD = "World PvP"
ns.UNKNOWN_CLASS = "UNKNOWN"

local KB_STATISTIC = 1491           -- "Battleground Killing Blows"
local SETTLE = 0.6                  -- seconds to wait before deciding who a hidden kill was
local PLATE_BEFORE = 0.3            -- a victim's nameplate may vanish just before the kill event
local RECAP_DELAYS = { 1, 2, 3, 6 } -- seconds between attempts to read the death recap
local DEATH_COOLDOWN = 5            -- PLAYER_DEAD can fire twice for one death
local RECAP_MAX_AGE = 60            -- an older recap belongs to an earlier death
local RECONCILE_DELAY = 15          -- let late deaths resolve before comparing with the scoreboard
local MAX_SEEN = 2000

local run            -- where we are now: { char, place, isBG, partial, k, d }
local kbBase         -- battleground killing blows already accounted for
local deadPlates = {}
local seen = {}      -- enemy player name -> class, or false when two classes share the name
local seenCount = 0
local usedRecaps = {}
local lastDeath, deathToken = nil, 0

Versus.debug = { read = 0, hidden = 0, kills = 0, unmatched = 0, deaths = 0, killers = 0 }
local count = Versus.debug

---------------------------------------------------------------------------
-- Reading things the game may hide
---------------------------------------------------------------------------

-- First result of fn, or nil if it errors, is missing or is secret.
local function Read(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or (issecretvalue and issecretvalue(v)) then return nil end
    return v
end

local function IsSecret(v)
    if issecretvalue and issecretvalue(v) then return true end
    return issecrettable ~= nil and type(v) == "table" and issecrettable(v) == true
end

-- An enemy player as { class, name }, or nil. Keeps working for a nameplate that is going away.
local function EnemyPlayer(unit)
    if Read(UnitIsPlayer, unit) ~= true or Read(UnitCanAttack, "player", unit) ~= true then return nil end
    local ok, _, class = pcall(UnitClass, unit)
    class = ok and ns.String(class)
    if not class then return nil end
    local ok2, name, second = pcall(UnitName, unit)
    return { class = class, name = ok2 and ns.String(name) or nil, second = ok2 and ns.String(second) or nil }
end

local function ClassFromGUID(guid)
    local ok, _, class = pcall(GetPlayerInfoByGUID, guid)
    class = ok and ns.String(class)
    if class then return class end
    if C_PvP and C_PvP.GetScoreInfoByPlayerGuid then
        local ok2, info = pcall(C_PvP.GetScoreInfoByPlayerGuid, guid)
        if ok2 and type(info) == "table" and not IsSecret(info) then return ns.String(info.classToken) end
    end
    return nil
end

local function ClassFromScoreboard(name)
    if not (C_PvP and C_PvP.GetScoreInfo) then return nil end
    local found
    for i = 1, ns.Number(Read(GetNumBattlefieldScores)) or 0 do
        local info = Read(C_PvP.GetScoreInfo, i)
        local who = type(info) == "table" and not IsSecret(info) and ns.String(info.name)
        if who and (who == name or Ambiguate(who, "none") == Ambiguate(name, "none")) then
            local class = ns.String(info.classToken)
            if found and class ~= found then return nil end -- two players, same name
            found = class
        end
    end
    return found
end

local function Remember(unit)
    if not run then return end
    local p = EnemyPlayer(unit)
    if not p or not p.name then return end
    local function note(name)
        if seen[name] == nil then
            seenCount = seenCount + 1
            seen[name] = p.class
        elseif seen[name] ~= p.class then
            seen[name] = false
        end
    end
    if seenCount > MAX_SEEN then
        wipe(seen)
        seenCount = 0
    end
    note(p.name)
    if p.second then -- a realm on retail, a surname on Forever
        note(p.name .. "-" .. p.second)
        note(p.name .. " " .. p.second)
    end
end

---------------------------------------------------------------------------
-- Where we are, and counting
---------------------------------------------------------------------------

local function Place()
    local isBG, name, _, instanceType = ns.InBattleground()
    if isBG then return ns.NormalizeBG(name or "Unknown Battleground"), true end
    if instanceType == "none" then return ns.WORLD, false end
    return nil -- arenas, dungeons and so on
end

local function NewRun(partial)
    local place, isBG = Place()
    if not place then
        run = nil
        return nil
    end
    run = { char = ns.charKey, place = place, isBG = isBG, partial = partial, k = 0, d = 0 }
    return run
end

-- The current run. Epic zones can turn into a battleground without a loading screen.
local function CurrentRun()
    if run and Place() == run.place and run.char == ns.charKey then return run end
    return NewRun(true)
end

-- kind is "k" (we killed them) or "d" (they killed us).
local function Add(where, class, kind, amount)
    local db = ns.db.versus
    local char = db[where.char] or {}
    db[where.char] = char
    local place = char[where.place] or {}
    char[where.place] = place
    local entry = place[class] or { k = 0, d = 0 }
    place[class] = entry
    entry[kind] = entry[kind] + (amount or 1)
    where[kind] = where[kind] + (amount or 1)
    if ns.UI and ns.UI.Refresh then ns.UI:Refresh() end
end

-- Called once the match is recorded, with the final scoreboard.
function Versus:MatchEnded(match)
    local where = run
    if not where or not where.isBG or where.partial or where.place ~= match.bg then return end
    C_Timer.After(RECONCILE_DELAY, function()
        local missingKills = (match.kb or 0) - where.k
        local missingDeaths = (match.deaths or 0) - where.d
        if missingKills > 0 then Add(where, ns.UNKNOWN_CLASS, "k", missingKills) end
        if missingDeaths > 0 then Add(where, ns.UNKNOWN_CLASS, "d", missingDeaths) end
    end)
end

---------------------------------------------------------------------------
-- Kills
---------------------------------------------------------------------------

local function CreditKill(where, class)
    count.kills = count.kills + 1
    Add(where, class, "k")
end

-- The client may not know a player yet the first time it is asked about them.
local function CreditKillByGUID(where, guid, attempt)
    local class = ClassFromGUID(guid)
    if class then
        CreditKill(where, class)
    elseif attempt < 3 then
        C_Timer.After(1, function() CreditKillByGUID(where, guid, attempt + 1) end)
    elseif where.isBG then
        count.unmatched = count.unmatched + 1 -- MatchEnded picks it up
    else
        CreditKill(where, ns.UNKNOWN_CLASS)
    end
end

local function KillingBlowStat()
    local v = Read(GetStatistic, KB_STATISTIC)
    if type(v) == "number" then return v end
    if type(v) == "string" then return tonumber((v:gsub("[^%d]", ""))) or 0 end -- "--" before the first
    return nil
end

local function FindVictim(kill)
    local first
    for _, p in ipairs(deadPlates) do
        if not p.claimed and p.t >= kill.t - PLATE_BEFORE and p.t <= kill.t + SETTLE then
            if kill.target and p.name and p.name == kill.target.name then return p end
            first = first or p
        end
    end
    if first then return first end
    if kill.targetDied then return kill.target end
    return nil
end

local function SettleHiddenKill(kill)
    local kb = KillingBlowStat()
    if not kb or not kbBase then return end
    if kb <= kbBase then -- a teammate's kill
        kbBase = kb
        return
    end
    kbBase = kbBase + 1 -- claim one, so a second kill in the same moment gets the next
    local victim = FindVictim(kill)
    if victim then
        victim.claimed = true
        CreditKill(kill.where, victim.class)
    else
        count.unmatched = count.unmatched + 1 -- an NPC, or a player we never saw
    end
end

local function OnHiddenKill(where)
    if not kbBase then -- nothing to compare with yet; start counting from here
        kbBase = KillingBlowStat()
        return
    end
    local kill = { where = where, t = GetTime() }
    for _, unit in ipairs({ "target", "softenemy" }) do
        kill.target = EnemyPlayer(unit)
        if kill.target then
            kill.targetDied = Read(UnitIsDeadOrGhost, unit) == true
            break
        end
    end
    C_Timer.After(SETTLE, function() SettleHiddenKill(kill) end)
end

local function OnPartyKill(attacker, target)
    local where = CurrentRun()
    if not where then return end
    local killer, victim = ns.String(attacker), ns.String(target)
    if killer and victim then
        count.read = count.read + 1
        local mine = killer == ns.String(Read(UnitGUID, "player")) or killer == ns.String(Read(UnitGUID, "pet"))
        if mine and victim:find("^Player%-") then CreditKillByGUID(where, victim, 1) end
    elseif not killer and where.isBG then
        count.hidden = count.hidden + 1
        OnHiddenKill(where)
    end
end

local function OnPlateRemoved(unit)
    if not run or not run.isBG or not ns.String(unit) then return end
    if Read(UnitIsDeadOrGhost, unit) ~= true then return end -- it only left our view
    local p = EnemyPlayer(unit)
    if not p then return end
    p.t = GetTime()
    while deadPlates[1] and p.t - deadPlates[1].t > 5 do table.remove(deadPlates, 1) end
    deadPlates[#deadPlates + 1] = p
end

---------------------------------------------------------------------------
-- Deaths
---------------------------------------------------------------------------

-- The id of our newest death in the built-in damage meter that we haven't used yet.
local function RecapFromMeter()
    local types, sessions = Enum and Enum.DamageMeterType, Enum and Enum.DamageMeterSessionType
    if not (C_DamageMeter and C_DamageMeter.GetCombatSessionFromType and types and types.Deaths and sessions) then return nil end
    for _, kind in ipairs({ "Current", "Overall" }) do
        local session = sessions[kind] and Read(C_DamageMeter.GetCombatSessionFromType, sessions[kind], types.Deaths)
        if type(session) == "table" and not IsSecret(session) and type(session.combatSources) == "table" and not IsSecret(session.combatSources) then
            local best, bestTime
            for _, source in ipairs(session.combatSources) do
                local id, when = ns.Number(source.deathRecapID), ns.Number(source.deathTimeSeconds)
                if not IsSecret(source.isLocalPlayer) and source.isLocalPlayer and id and id > 0 and when
                    and not usedRecaps[id] and (not bestTime or when > bestTime) then
                    best, bestTime = id, when
                end
            end
            local length = ns.Number(session.durationSeconds)
            if best and (not length or length - bestTime <= RECAP_MAX_AGE) then return best end
        end
    end
    return nil
end

-- Who landed the killing blow, from one recap: class, or nil plus whether the recap was hidden.
-- When something else finished us (a pet, a fall, a guard), the last player who hit us gets it.
local function KillerFromRecap(id)
    if not (C_DeathRecap and C_DeathRecap.GetRecapEvents) then return nil, true end
    local events = Read(C_DeathRecap.GetRecapEvents, id)
    if type(events) ~= "table" or IsSecret(events) or type(events[1]) ~= "table" or IsSecret(events[1]) then return nil, true end

    local stamp = ns.Number(events[1].timestamp)
    if stamp and stamp > 1e9 and math.abs(time() - stamp) > RECAP_MAX_AGE then return nil, true end

    local me, hidden = ns.String(Read(UnitGUID, "player")), false
    for _, e in ipairs(events) do
        if IsSecret(e) or IsSecret(e.sourceGUID) or IsSecret(e.sourceName) then
            hidden = true
        else
            local guid, name = ns.String(e.sourceGUID), ns.String(e.sourceName)
            local class
            if guid then
                if guid ~= me and guid:find("^Player%-") then class = ClassFromGUID(guid) end
            elseif name then
                class = ClassFromScoreboard(name) or seen[name] or nil
            end
            if class then return class end
        end
    end
    return nil, hidden
end

local function FindKiller()
    local class, hidden = KillerFromRecap(nil)
    if class or not hidden then return class, hidden end
    local id = RecapFromMeter()
    if not id then return nil, true end
    class, hidden = KillerFromRecap(id)
    if class then usedRecaps[id] = true end
    return class, hidden
end

local function TryDeath(where, token, attempt)
    if token ~= deathToken then return end -- died again since
    local ok, class, hidden = pcall(FindKiller)
    if ok and class then
        count.killers = count.killers + 1
        Add(where, class, "d")
    elseif (not ok or hidden or where.isBG) and RECAP_DELAYS[attempt + 1] then
        C_Timer.After(RECAP_DELAYS[attempt + 1], function() TryDeath(where, token, attempt + 1) end)
    end
end

local function OnPlayerDead()
    local where = CurrentRun()
    if not where or Read(UnitIsFeignDeath, "player") == true then return end
    local now = GetTime()
    if lastDeath and now - lastDeath < DEATH_COOLDOWN then return end
    lastDeath = now
    count.deaths = count.deaths + 1
    deathToken = deathToken + 1
    local token = deathToken
    if where.isBG and RequestBattlefieldScoreData then pcall(RequestBattlefieldScoreData) end
    C_Timer.After(RECAP_DELAYS[1], function() TryDeath(where, token, 1) end)
end

---------------------------------------------------------------------------

function Versus:PrintDebug()
    ns.Print("Vs. class: %d kills counted (%d kill events readable, %d hidden, %d of yours unmatched), %d deaths, %d with a known killer.",
        count.kills, count.read, count.hidden, count.unmatched, count.deaths, count.killers)
    ns.Print("  battleground kill statistic=%s, death recap=%s, damage meter=%s",
        tostring(KillingBlowStat()),
        C_DeathRecap and C_DeathRecap.GetRecapEvents and "yes" or "no",
        C_DamageMeter and C_DamageMeter.GetCombatSessionFromType and "yes" or "no")
end

function Versus:Init()
    NewRun(true)
    ns.On("PLAYER_ENTERING_WORLD", function(isLogin, isReload)
        kbBase = KillingBlowStat()
        wipe(deadPlates)
        NewRun(isLogin == true or isReload == true)
    end)
    ns.On("PARTY_KILL", OnPartyKill)
    ns.On("PLAYER_DEAD", OnPlayerDead)
    ns.On("NAME_PLATE_UNIT_REMOVED", OnPlateRemoved)
    ns.On("NAME_PLATE_UNIT_ADDED", Remember)
    ns.On("PLAYER_TARGET_CHANGED", function() Remember("target") end)
end
