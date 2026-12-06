-- Data.lua: this character's records. Who is on the hit list, and for every enemy player you have fought: kills, deaths, last seen.
local ADDON_NAME, N = ...

local MAX_UNLISTED = 800     -- most enemy players remembered that are not on the hit list (oldest quiet ones are dropped)

function N.MyKey()
    local n = UnitName and UnitName("player")
    local r = N.MyRealm and N.MyRealm()
    if type(n) ~= "string" or N.IsSecret(n) or n == "" then return nil end
    return n .. "-" .. (r or "?")
end

-- This character's record store, made on first use.
function N.Store()
    if not (N.db and BountyhoundDB) then return nil end
    local key = N.MyKey()
    if not key then return nil end
    local c = BountyhoundDB.chars[key]
    if not c then
        c = { players = {}, log = {}, totals = {} }
        BountyhoundDB.chars[key] = c
    end
    c.players = c.players or {}
    c.log = c.log or {}
    local t = c.totals or {}
    c.totals = t
    t.kills, t.kb, t.deaths, t.likely, t.streak, t.best, t.rev = t.kills or 0, t.kb or 0, t.deaths or 0, t.likely or 0, t.streak or 0, t.best or 0, t.rev or 0
    c.realm = N.MyRealm()
    return c
end

---------------------------------------------------------------------------
-- Players
---------------------------------------------------------------------------
function N.Get(full)
    local s = N.Store()
    return s and full and s.players[N.Key(full)] or nil
end

-- the record for a player, made if missing
function N.Player(full)
    local s = N.Store()
    if not (s and full) then return nil end
    local k = N.Key(full)
    local p = s.players[k]
    if not p then
        local name, realm = full:match("^([^%-]+)%-(.+)$")
        p = { name = name or full, realm = realm, k = 0, kb = 0, d = 0, dg = 0, first = time(), prio = 2 }
        s.players[k] = p
        N.Prune()
    end
    return p
end

function N.FullOf(p) return p.realm and (p.name .. "-" .. p.realm) or p.name end

-- keep the unlisted records from growing without end
function N.Prune()
    local s = N.Store()
    if not s then return end
    local n, unlisted = 0, {}
    for k, p in pairs(s.players) do
        if not p.list then n = n + 1 unlisted[#unlisted + 1] = { k = k, t = p.last or p.first or 0, w = (p.k or 0) + (p.d or 0) + (p.dg or 0) } end
    end
    if n <= MAX_UNLISTED then return end
    table.sort(unlisted, function(a, b) if a.w ~= b.w then return a.w < b.w end return a.t < b.t end)
    for i = 1, n - MAX_UNLISTED do s.players[unlisted[i].k] = nil end
end

-- what you know about a player from seeing them
function N.Learn(p, info)
    if not (p and info) then return end
    if info.class then p.class = info.class end
    if info.level then p.level = info.level end
    if info.guild ~= nil then p.guild = info.guild ~= "" and info.guild or nil end
    if info.race then p.race = info.race end
end

function N.ListAdd(full, info)
    local p = N.Player(full)
    if not p then return nil end
    local was = p.list
    p.list = true
    p.added = p.added or time()
    if info then N.Learn(p, info) end
    N.Fire("listChanged", p, not was)
    return p, not was
end

function N.ListRemove(full)
    local p = N.Get(full)
    if not p then return false end
    p.list = nil
    p.auto = nil
    -- a player with no history at all is forgotten
    if (p.k or 0) + (p.d or 0) + (p.dg or 0) == 0 then
        local s = N.Store()
        s.players[N.Key(full)] = nil
    end
    N.Fire("listChanged", p, false)
    return true
end

function N.SetNote(full, note)
    local p = N.Get(full)
    if not p then return end
    note = N.Trim(note)
    p.note = note ~= "" and note or nil
end

function N.CyclePrio(full)
    local p = N.Get(full)
    if not p then return end
    p.prio = ((p.prio or 2) % 3) + 1    -- 1 high, 2 normal, 3 low
    N.Fire("listChanged", p, false)
    return p.prio
end

N.PRIO = { { "High", "ff5050" }, { "Normal", "ffd140" }, { "Low", "9aa0a8" } }

function N.Deaths(p)
    return (p.d or 0) + ((N.db and N.db.countLikely) and (p.dg or 0) or 0)
end

-- players sorted by a score, highest first; only those scoring above zero
function N.Ranked(score, listedOnly)
    local s = N.Store()
    local out = {}
    if not s then return out end
    for _, p in pairs(s.players) do
        if not listedOnly or p.list then
            local v = score(p)
            if v and v > 0 then out[#out + 1] = p end
        end
    end
    table.sort(out, function(a, b)
        local x, y = score(a), score(b)
        if x ~= y then return x > y end
        return (a.last or 0) > (b.last or 0)
    end)
    return out
end

function N.Nemesis()
    local list = N.Ranked(N.Deaths)
    return list[1]
end
function N.Prey()
    local list = N.Ranked(function(p) return p.k or 0 end)
    return list[1]
end

---------------------------------------------------------------------------
-- The log
---------------------------------------------------------------------------
local function LogAdd(entry)
    local s = N.Store()
    if not s then return end
    entry.t = time()
    entry.zone = N.Zone()
    table.insert(s.log, 1, entry)
    local keep = (N.db and N.db.keepLog) or 100
    while #s.log > keep do table.remove(s.log) end
end

---------------------------------------------------------------------------
-- Kills. A killing blow and an honorable-kill message can both arrive for one kill, so a second report of the same
-- player within a few seconds is merged into the first.
---------------------------------------------------------------------------
local recentKill = {}
local KILL_MERGE = 8

function N.RecordKill(full, how, info)
    if not (N.db and N.db.trackKills) then return end
    local s = N.Store()
    if not (s and full) then return end
    local k = N.Key(full)
    local now = GetTime()
    local r = recentKill[k]
    local p = N.Player(full)
    if not p then return end
    if info then N.Learn(p, info) end
    if r and now - r.t < KILL_MERGE then
        if how == "blow" and not r.blow then
            r.blow = true
            p.kb = (p.kb or 0) + 1
            s.totals.kb = s.totals.kb + 1
            if r.entry then r.entry.blow = true end
        end
        return
    end
    local entry = { kind = "kill", who = full, blow = how == "blow" or nil }
    recentKill[k] = { t = now, blow = how == "blow", entry = entry }
    local totals = s.totals
    local revenge = (p.d or 0) + (p.dg or 0) > 0
    p.k = (p.k or 0) + 1
    totals.kills = totals.kills + 1
    if how == "blow" then p.kb = (p.kb or 0) + 1 totals.kb = totals.kb + 1 end
    totals.streak = totals.streak + 1
    if totals.streak > totals.best then totals.best = totals.streak end
    p.last, p.lastKill, p.zone = time(), time(), N.Zone()
    if revenge then
        totals.rev = totals.rev + 1
        entry.revenge = true
    end
    LogAdd(entry)
    N.Fire("recorded", "kill", p, entry)
end

---------------------------------------------------------------------------
-- Deaths. sure: the combat log named the killer. Otherwise the player was only the one clearly on you ("likely").
---------------------------------------------------------------------------
local lastDeath = -100
function N.RecordDeath(full, sure, info)
    if not (N.db and N.db.trackDeaths) then return end
    local s = N.Store()
    if not (s and full) then return end
    local now = GetTime()
    if now - lastDeath < 10 then return end
    lastDeath = now
    local p = N.Player(full)
    if not p then return end
    if info then N.Learn(p, info) end
    local totals = s.totals
    totals.deaths = totals.deaths + 1
    if sure then p.d = (p.d or 0) + 1 else p.dg = (p.dg or 0) + 1 totals.likely = totals.likely + 1 end
    totals.streak = 0
    p.last, p.lastDeath, p.zone = time(), time(), N.Zone()
    local entry = { kind = "death", who = full, sure = sure and true or nil }
    LogAdd(entry)
    local limit = N.db.autoAddDeaths or 0
    if limit > 0 and not p.list and N.Deaths(p) >= limit then
        p.list, p.added, p.auto = true, time(), true
        N.Print(("%s has killed you %d times and is now on your hit list."):format(N.Short(full), N.Deaths(p)))
        N.Fire("listChanged", p, true)
    end
    N.Fire("recorded", "death", p, entry)
end

-- the first death of a session needs no merge window; this lets a test start fresh
function N.ResetMerge() recentKill = {} lastDeath = -100 end

function N.ClearStats()
    local s = N.Store()
    if not s then return end
    for _, p in pairs(s.players) do p.k, p.kb, p.d, p.dg = 0, 0, 0, 0 p.lastKill, p.lastDeath = nil, nil end
    s.log = {}
    s.totals = {}
    N.Store()
    N.ResetMerge()
    N.Fire("recorded")
end

function N.ClearAll()
    local key = N.MyKey()
    if key and BountyhoundDB then BountyhoundDB.chars[key] = nil end
    N.Store()
    N.ResetMerge()
    N.Fire("listChanged")
end
