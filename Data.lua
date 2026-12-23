-- Data.lua: this character's records. Who is on the hit list, and for every enemy player you have fought: kills,
-- deaths, damage, last seen. Plus the totals, tallies and the log the Stats tab is built from.
local ADDON_NAME, N = ...

local MAX_UNLISTED = 800     -- most enemy players remembered that are not on the list (oldest quiet ones are dropped)
local MAX_FRIENDS = 300      -- most healing partners remembered

function N.MyKey()
    local first, second
    if UnitName then first, second = UnitName("player") end
    local name = N.JoinName(first, second)
    local realm = N.MyRealm()
    if not name then return nil end                  -- the game has not said who this is yet; try again later
    return name .. "-" .. (realm or "")             -- no realm known at all: records are still kept, under the name alone
end

local cache
function N.ResetStoreCache() cache = nil end

local TOTALS = { "kills", "kb", "deaths", "likely", "streak", "best", "rev", "dstreak", "worst", "giant", "bully", "ganked",
    "dmgDone", "dmgTaken", "healDone", "healTaken" }

-- This character's record store, made on first use. nil until the game says which character this is.
function N.Store()
    if not (N.db and WrathDB) then return nil end
    if cache then return cache end
    local key = N.MyKey()
    if not key then return nil end
    local c = WrathDB.chars[key]
    if not c then
        c = { players = {}, log = {}, totals = {} }
        WrathDB.chars[key] = c
    end
    c.players = c.players or {}
    c.log = c.log or {}
    c.friends = c.friends or {}
    c.days = c.days or {}
    c.byClassK, c.byClassD = c.byClassK or {}, c.byClassD or {}
    c.byZoneK, c.byZoneD = c.byZoneK or {}, c.byZoneD or {}
    c.byGuildK, c.byGuildD = c.byGuildK or {}, c.byGuildD or {}
    c.byRaceK, c.byRaceD = c.byRaceK or {}, c.byRaceD or {}
    c.where = c.where or { wk = 0, wd = 0, bk = 0, bd = 0 }
    c.totals = c.totals or {}
    for _, f in ipairs(TOTALS) do c.totals[f] = c.totals[f] or 0 end
    c.realm = N.MyRealm()
    cache = c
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
    if info.name and info.name ~= p.name and info.name:lower() == (p.name or ""):lower() then p.name = info.name end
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
    if (p.k or 0) + (p.d or 0) + (p.dg or 0) + (p.dd or 0) + (p.dt or 0) == 0 then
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

function N.Nemesis() return N.Ranked(N.Deaths)[1] end
function N.Prey() return N.Ranked(function(p) return p.k or 0 end)[1] end

---------------------------------------------------------------------------
-- The log and the day counters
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

local function Bump(tbl, key)
    if key == nil or key == "" then return end
    tbl[key] = (tbl[key] or 0) + 1
end

-- world (open world) versus battleground / arena, for the kill and death split
local function WhereBump(s, kind)
    local inst, typ = false, nil
    if IsInInstance then inst, typ = IsInInstance() end
    local bg = inst and (typ == "pvp" or typ == "arena")
    local w = s.where
    if not w then return end
    local f = (bg and "b" or "w") .. kind
    w[f] = (w[f] or 0) + 1
end

local function DayBump(s, field)
    local d = date("%Y-%m-%d")
    local day = s.days[d]
    if not day then
        day = { k = 0, d = 0 }
        s.days[d] = day
        local keys = {}
        for k in pairs(s.days) do keys[#keys + 1] = k end
        table.sort(keys)
        while #keys > 30 do s.days[table.remove(keys, 1)] = nil end
    end
    day[field] = day[field] + 1
end

local function MyLevel()
    local l = UnitLevel and UnitLevel("player")
    if type(l) == "number" and not N.IsSecret(l) then return l end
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
    totals.dstreak = 0
    p.last, p.lastKill, p.zone = time(), time(), N.Zone()
    if revenge then totals.rev = totals.rev + 1 entry.revenge = true end
    local me, lvl = MyLevel(), p.level
    if me and lvl and lvl > 0 then
        if lvl - me >= 3 then totals.giant = totals.giant + 1 entry.giant = true end
        if me - lvl >= 10 then totals.bully = totals.bully + 1 entry.bully = true end
        if not s.topVictim or lvl > s.topVictim.level then s.topVictim = { level = lvl, who = full } end
    end
    Bump(s.byClassK, p.class)
    Bump(s.byZoneK, N.Zone())
    Bump(s.byGuildK, p.guild)
    Bump(s.byRaceK, p.race)
    WhereBump(s, "k")
    DayBump(s, "k")
    LogAdd(entry)
    N.Fire("recorded", "kill", p, entry)
end

---------------------------------------------------------------------------
-- Deaths. sure: an enemy player was seen hitting you. Otherwise the player was only the one clearly on you ("likely").
-- attackers: how many different enemy players hit you shortly before you died.
---------------------------------------------------------------------------
local lastDeath = -100
function N.RecordDeath(full, sure, info, attackers)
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
    totals.dstreak = totals.dstreak + 1
    if totals.dstreak > totals.worst then totals.worst = totals.dstreak end
    p.last, p.lastDeath, p.zone = time(), time(), N.Zone()
    local entry = { kind = "death", who = full, sure = sure and true or nil }
    if attackers and attackers >= 2 then entry.n = attackers end
    if attackers and attackers >= 3 then totals.ganked = totals.ganked + 1 entry.ganked = true end
    Bump(s.byClassD, p.class)
    Bump(s.byZoneD, N.Zone())
    Bump(s.byGuildD, p.guild)
    Bump(s.byRaceD, p.race)
    WhereBump(s, "d")
    DayBump(s, "d")
    LogAdd(entry)
    local limit = N.db.autoAddDeaths or 0
    if limit > 0 and not p.list and N.Deaths(p) >= limit then
        p.list, p.added, p.auto = true, time(), true
        N.Print(("%s has killed you %d times and is now on your list."):format(N.Short(full), N.Deaths(p)))
        N.Fire("listChanged", p, true)
    end
    N.Fire("recorded", "death", p, entry)
end

---------------------------------------------------------------------------
-- Damage and healing, read from the combat chat lines
---------------------------------------------------------------------------
local function Big(s, field, amount, spell, who)
    local b = s[field]
    if not b or amount > b.amount then s[field] = { amount = amount, spell = spell, who = who, t = time() } end
end

-- dir "done": you hurt enemy player `full`; "taken": enemy player `full` hurt you
function N.RecordDamage(full, amount, spell, dir)
    if type(amount) ~= "number" or amount <= 0 then return end
    local s = N.Store()
    if not (s and full) then return end
    local p = N.Player(full)
    if not p then return end
    if dir == "done" then
        p.dd = (p.dd or 0) + amount
        s.totals.dmgDone = s.totals.dmgDone + amount
        Big(s, "bigDone", amount, spell, full)
    else
        p.dt = (p.dt or 0) + amount
        s.totals.dmgTaken = s.totals.dmgTaken + amount
        Big(s, "bigTaken", amount, spell, full)
    end
    p.last = time()
end

-- dir "done": you healed `full`; "taken": `full` healed you
function N.RecordHeal(full, amount, spell, dir)
    if type(amount) ~= "number" or amount <= 0 then return end
    local s = N.Store()
    if not (s and full) then return end
    local k = N.Key(full)
    local f = s.friends[k]
    if not f then
        local name, realm = full:match("^([^%-]+)%-(.+)$")
        f = { name = name or full, realm = realm, to = 0, by = 0 }
        s.friends[k] = f
        local n, list = 0, {}
        for key, v in pairs(s.friends) do n = n + 1 list[#list + 1] = { key = key, w = v.to + v.by } end
        if n > MAX_FRIENDS then
            table.sort(list, function(a, b) return a.w < b.w end)
            for i = 1, n - MAX_FRIENDS do s.friends[list[i].key] = nil end
        end
    end
    if dir == "done" then
        f.to = f.to + amount
        s.totals.healDone = s.totals.healDone + amount
        Big(s, "bigHealDone", amount, spell, full)
    else
        f.by = f.by + amount
        s.totals.healTaken = s.totals.healTaken + amount
        Big(s, "bigHealTaken", amount, spell, full)
    end
end

-- the first death of a session needs no merge window; this lets a test start fresh
function N.ResetMerge() recentKill = {} lastDeath = -100 end

function N.ClearStats()
    local s = N.Store()
    if not s then return end
    for _, p in pairs(s.players) do
        p.k, p.kb, p.d, p.dg, p.dd, p.dt = 0, 0, 0, 0, nil, nil
        p.lastKill, p.lastDeath = nil, nil
    end
    s.log, s.friends, s.days = {}, {}, {}
    s.byClassK, s.byClassD, s.byZoneK, s.byZoneD = {}, {}, {}, {}
    s.byGuildK, s.byGuildD, s.byRaceK, s.byRaceD = {}, {}, {}, {}
    s.where = { wk = 0, wd = 0, bk = 0, bd = 0 }
    s.topVictim, s.bigDone, s.bigTaken, s.bigHealDone, s.bigHealTaken = nil, nil, nil, nil, nil
    s.pvp = nil
    s.totals = {}
    N.ResetStoreCache()
    N.Store()
    N.ResetMerge()
    N.Fire("recorded")
end

function N.ClearAll()
    local key = N.MyKey()
    if key and WrathDB then WrathDB.chars[key] = nil end
    N.ResetStoreCache()
    N.Store()
    N.ResetMerge()
    N.Fire("listChanged")
end
