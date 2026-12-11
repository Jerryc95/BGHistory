-- Aggregates recorded matches (plus totals imported from v1) for display.
local _, ns = ...

local Stats = {}
ns.Stats = Stats

function ns.FormatDuration(sec)
    sec = math.floor(sec or 0)
    local h, m, s = math.floor(sec / 3600), math.floor(sec % 3600 / 60), sec % 60
    if h > 0 then return ("%d:%02d:%02d"):format(h, m, s) end
    return ("%d:%02d"):format(m, s)
end

local function Matches(match, filter)
    if filter.char and match.char ~= filter.char then return false end
    if filter.bg and match.bg ~= filter.bg then return false end
    return true
end

-- filter = { char = "Name-Realm" or nil for account, bg = name or nil for all }
function Stats:Get(filter)
    filter = filter or {}
    local s = {
        games = 0, wins = 0, losses = 0, draws = 0, unknown = 0,
        kb = 0, hk = 0, deaths = 0, honor = 0,
        statGames = 0,           -- games where the scoreboard was readable
        durTotal = 0, durGames = 0,
        streak = 0,              -- positive = wins in a row, negative = losses
        bestStreak = 0,
        factionGames = { [0] = 0, [1] = 0 },
        factionWins = { [0] = 0, [1] = 0 },
    }

    local run = 0
    for _, m in ipairs(ns.db.matches) do
        if Matches(m, filter) then
            s.games = s.games + 1
            if m.result == "win" then
                s.wins = s.wins + 1
                run = run > 0 and run + 1 or 1
            elseif m.result == "loss" then
                s.losses = s.losses + 1
                run = run < 0 and run - 1 or -1
            elseif m.result == "draw" then
                s.draws = s.draws + 1
                run = 0
            else
                s.unknown = s.unknown + 1
            end
            if run > s.bestStreak then s.bestStreak = run end

            if m.faction == 0 or m.faction == 1 then
                s.factionGames[m.faction] = s.factionGames[m.faction] + 1
                if m.result == "win" then
                    s.factionWins[m.faction] = s.factionWins[m.faction] + 1
                end
            end
            if m.kb or m.hk or m.deaths then
                s.statGames = s.statGames + 1
                s.kb = s.kb + (m.kb or 0)
                s.hk = s.hk + (m.hk or 0)
                s.deaths = s.deaths + (m.deaths or 0)
            end
            s.honor = s.honor + (m.honor or 0)
            if m.dur and m.dur > 0 then
                s.durTotal = s.durTotal + m.dur
                s.durGames = s.durGames + 1
            end
        end
    end
    s.streak = run

    -- Totals imported from v1 have no per-game detail, only sums.
    for charKey, perBG in pairs(ns.db.legacy) do
        if not filter.char or filter.char == charKey then
            for bg, t in pairs(perBG) do
                if not filter.bg or filter.bg == bg then
                    s.wins = s.wins + (t.wins or 0)
                    s.losses = s.losses + (t.losses or 0)
                    s.games = s.games + (t.wins or 0) + (t.losses or 0)
                    s.kb = s.kb + (t.killingBlows or 0)
                    s.hk = s.hk + (t.honorableKills or 0)
                    s.deaths = s.deaths + (t.deaths or 0)
                    s.statGames = s.statGames + (t.wins or 0) + (t.losses or 0)
                end
            end
        end
    end

    local decided = s.wins + s.losses
    s.winRate = decided > 0 and s.wins / decided or nil
    s.kd = s.deaths > 0 and s.kb / s.deaths or (s.kb > 0 and s.kb or nil)
    s.avgDuration = s.durGames > 0 and s.durTotal / s.durGames or nil
    return s
end

-- Newest first.
function Stats:Recent(filter, limit)
    filter = filter or {}
    local out = {}
    local matches = ns.db.matches
    for i = #matches, 1, -1 do
        local m = matches[i]
        if Matches(m, filter) then
            out[#out + 1] = m
            if limit and #out >= limit then break end
        end
    end
    return out
end

-- Battlegrounds to list: the ones this client offers, in its order, then any
-- others that appear in recorded or imported data.
function Stats:Battlegrounds()
    local list, seen = {}, {}
    local function add(name)
        if name and not seen[name] then
            seen[name] = true
            list[#list + 1] = name
        end
    end

    if GetNumBattlegroundTypes and GetBattlegroundInfo then
        local okCount, count = pcall(GetNumBattlegroundTypes)
        for i = 1, (okCount and ns.Number(count) or 0) do
            local ok, name, _, isHoliday, isRandom = pcall(GetBattlegroundInfo, i)
            if ok and not isHoliday and not isRandom then
                add(ns.NormalizeBG(ns.String(name)))
            end
        end
    end

    local extra, extraSeen = {}, {}
    local function addExtra(name)
        if name and not seen[name] and not extraSeen[name] then
            extraSeen[name] = true
            extra[#extra + 1] = name
        end
    end
    for _, m in ipairs(ns.db.matches) do addExtra(m.bg) end
    for _, places in pairs(ns.db.versus) do
        for place in pairs(places) do
            if place ~= ns.WORLD then addExtra(place) end
        end
    end
    for _, perBG in pairs(ns.db.legacy) do
        for bg in pairs(perBG) do addExtra(bg) end
    end
    table.sort(extra)
    for _, name in ipairs(extra) do add(name) end

    return list
end

-- Killing blows on, and deaths to, each enemy class.
-- filter = {
--   class = "MAGE" or nil,      only characters of that class
--   scope = "all", "world", or "bg" (with bg = name for just one)
-- }
-- Returns { [enemy class] = { k, d } } and the totals { k, d }.
function Stats:Versus(filter)
    local rows, total = {}, { k = 0, d = 0 }
    for charKey, places in pairs(ns.db.versus) do
        local info = ns.db.characters[charKey]
        if not filter.class or (info and info.class == filter.class) then
            for place, classes in pairs(places) do
                local include
                if filter.scope == "world" then
                    include = place == ns.WORLD
                elseif filter.scope == "bg" then
                    include = place ~= ns.WORLD and (not filter.bg or place == filter.bg)
                else
                    include = true
                end
                if include then
                    for class, e in pairs(classes) do
                        local row = rows[class] or { k = 0, d = 0 }
                        rows[class] = row
                        row.k, row.d = row.k + e.k, row.d + e.d
                        total.k, total.d = total.k + e.k, total.d + e.d
                    end
                end
            end
        end
    end
    return rows, total
end
