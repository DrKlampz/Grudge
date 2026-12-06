-- Track.lua: finds out who you kill and who kills you, and notices hit-list players coming into view.
--
-- The game hides some combat information from add-ons, so three sources are used and each fills in for the others:
--   1. the combat log (killing blows by you, damage done to you by enemy players, your own death)
--   2. the honorable-kill message in chat (every kill you take part in)
--   3. enemy players you can see (target, mouseover, nameplates) and whether they are on you; when the combat log
--      cannot name your killer, the enemy who was clearly on you is recorded as a "likely" killer
local ADDON_NAME, N = ...
local T = {}
N.Track = T

local band = (bit and bit.band) or (bit32 and bit32.band) or function(a, b)
    local r, m = 0, 1
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then r = r + m end
        a, b, m = math.floor(a / 2), math.floor(b / 2), m * 2
    end
    return r
end

local FLAG_PLAYER, FLAG_HOSTILE = 0x400, 0x40
local DAMAGE = { SWING_DAMAGE = true, RANGE_DAMAGE = true, SPELL_DAMAGE = true, SPELL_PERIODIC_DAMAGE = true, DAMAGE_SHIELD = true }
local HIT_WINDOW, ENGAGE_WINDOW = 8, 12

local stats = { clSeen = 0, clHidden = 0, honor = 0, honorHidden = 0, blows = 0, deathsSure = 0, deathsLikely = 0, deathsNone = 0, sights = 0 }
T.stats = stats

local hitMe, engaged, lastUpd = {}, {}, {}
local myGUID

local function IsSecret(v) return N.IsSecret(v) end

-- call an API safely; a hidden (secret) result comes back nil
local function B(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok or IsSecret(a) then return nil end
    return a, (not IsSecret(b)) and b or nil
end

local function IsEnemyPlayer(unit)
    local p = B(UnitIsPlayer, unit)
    if p ~= true then return false end
    local mine = N.MyFaction()
    local f = B(UnitFactionGroup, unit)
    if type(f) == "string" and mine then return f ~= mine end
    return B(UnitIsEnemy, "player", unit) == true
end

-- class, level, guild of a visible unit
local function Info(unit)
    local info = {}
    local ok, _, token = pcall(UnitClass, unit)
    if ok and type(token) == "string" and not IsSecret(token) then info.class = token end
    local lvl = B(UnitLevel, unit)
    if type(lvl) == "number" then info.level = lvl end
    local g = B(GetGuildInfo, unit)
    if type(g) == "string" and g ~= "" then info.guild = g end
    local rc = select(2, pcall(UnitRace, unit))
    if type(rc) == "string" and not IsSecret(rc) then info.race = rc end
    return info
end

local UNITS = { "target", "mouseover", "focus" }
for i = 1, 40 do UNITS[#UNITS + 1] = "nameplate" .. i end

-- find a visible unit by name to learn its class and level
local function InfoByName(full)
    for _, u in ipairs(UNITS) do
        if B(UnitExists, u) and N.UnitFull(u) == full and IsEnemyPlayer(u) then return Info(u) end
    end
end

---------------------------------------------------------------------------
-- Sightings
---------------------------------------------------------------------------
local function Sight(unit)
    if not B(UnitExists, unit) then return end
    if not IsEnemyPlayer(unit) then return end
    local full = N.UnitFull(unit)
    if not full then return end
    local key = N.Key(full)
    local now = GetTime()
    stats.sights = stats.sights + 1

    -- is this enemy on you right now? (strength 2: it targets you and is fighting; 1: it is your target and fighting)
    local fighting = B(UnitAffectingCombat, unit) == true
    if fighting then
        local onMe = B(UnitIsUnit, unit .. "target", "player") == true
        local mineT = unit == "target"
        if onMe or mineT then
            local e = engaged[key]
            local s = onMe and 2 or 1
            if not e then e = { full = full, s = s } engaged[key] = e end
            e.t = now
            if s > e.s then e.s = s end
        end
    end

    local p = N.Get(full)
    if not p then return end
    if not lastUpd[key] or now - lastUpd[key] > 5 then
        lastUpd[key] = now
        N.Learn(p, Info(unit))
        p.last, p.zone = time(), N.Zone()
    end
    if p.list and N.Alert then N.Alert.Spot(p, full) end
end
T.Sight = Sight
T.Info = Info
T.InfoByName = InfoByName

local function Sweep()
    for _, u in ipairs(UNITS) do Sight(u) end
end
T.Sweep = Sweep

---------------------------------------------------------------------------
-- Kills and deaths
---------------------------------------------------------------------------
local lastDied = -100
local function Died()
    if not (N.db and N.db.trackDeaths) then return end
    local now = GetTime()
    if now - lastDied < 5 then return end     -- the combat log and the death event both report one death
    lastDied = now
    Sweep()
    local best
    for _, h in pairs(hitMe) do
        if now - h.t <= HIT_WINDOW and (not best or h.t > best.t) then best = h end
    end
    if best then
        stats.deathsSure = stats.deathsSure + 1
        N.RecordDeath(best.full, true, InfoByName(best.full))
    else
        local pick
        for _, e in pairs(engaged) do
            if now - e.t <= ENGAGE_WINDOW then
                if not pick or e.s > pick.s or (e.s == pick.s and e.t > pick.t) then pick = e end
            end
        end
        if pick then
            stats.deathsLikely = stats.deathsLikely + 1
            N.RecordDeath(pick.full, false, InfoByName(pick.full))
        else
            stats.deathsNone = stats.deathsNone + 1
            N.Debug("you died and no enemy player was on you; not recorded")
        end
    end
    hitMe, engaged = {}, {}
end
T.Died = Died

local function OnCombatLog()
    if not CombatLogGetCurrentEventInfo then return end
    local _, sub, _, sg, sn, sf, _, dg, dn, df = CombatLogGetCurrentEventInfo()
    if sub == nil then return end
    if IsSecret(sub) or type(sub) ~= "string" then stats.clHidden = stats.clHidden + 1 return end
    local isDamage = DAMAGE[sub]
    if not (isDamage or sub == "PARTY_KILL" or sub == "UNIT_DIED") then return end
    if IsSecret(sg) or IsSecret(dg) then stats.clHidden = stats.clHidden + 1 return end
    if not myGUID then myGUID = B(UnitGUID, "player") end
    if not myGUID then return end
    stats.clSeen = stats.clSeen + 1

    if isDamage then
        if dg == myGUID and type(sf) == "number" and not IsSecret(sf) and not IsSecret(sn) and type(sn) == "string"
           and band(sf, FLAG_PLAYER) ~= 0 and band(sf, FLAG_HOSTILE) ~= 0 then
            local full = N.Full(sn)
            if full then
                local key = N.Key(full)
                local h = hitMe[key]
                if not h then h = { full = full } hitMe[key] = h end
                h.t = GetTime()
            end
        end
    elseif sub == "PARTY_KILL" then
        if sg == myGUID and type(df) == "number" and not IsSecret(df) and band(df, FLAG_PLAYER) ~= 0
           and type(dn) == "string" and not IsSecret(dn) then
            local full = N.Full(dn)
            if full then
                stats.blows = stats.blows + 1
                N.RecordKill(full, "blow", InfoByName(full))
            end
        end
    elseif sub == "UNIT_DIED" then
        if dg == myGUID then Died() end
    end
end

-- "%s dies, honorable kill Rank: %s (Estimated Honor Points: %d)" -> the pattern for this client's own wording
local honorPattern
local function BuildHonorPattern()
    local fmt = _G.COMBATLOG_HONORGAIN
    if type(fmt) ~= "string" then return nil end
    local p = fmt:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
    p = p:gsub("%%%%s", "(.-)"):gsub("%%%%d", "%%d+")
    return "^" .. p .. "$"
end

-- the name in an honorable-kill message, or nil
function N.ParseHonorKill(msg)
    if type(msg) ~= "string" or IsSecret(msg) then return nil end
    if honorPattern == nil then honorPattern = BuildHonorPattern() or false end
    if honorPattern then
        local name = msg:match(honorPattern)
        if name and name ~= "" then return name end
    end
    local name = msg:match("^(.-) dies, honorable kill")
    if name and name ~= "" then return name end
end

local function OnHonor(_, msg)
    if not (N.db and N.db.trackKills) then return end
    if msg ~= nil and IsSecret(msg) then stats.honorHidden = stats.honorHidden + 1 return end
    local name = N.ParseHonorKill(msg)
    if not name then return end
    local full = N.Full(name)
    if not full then return end
    stats.honor = stats.honor + 1
    N.RecordKill(full, "honor", InfoByName(full))
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
N.AddHook("loaded", function()
    N.On("PLAYER_ENTERING_WORLD", function() myGUID = B(UnitGUID, "player") N.Store() end)
    N.On("COMBAT_LOG_EVENT_UNFILTERED", OnCombatLog)
    N.On("CHAT_MSG_COMBAT_HONOR_GAIN", OnHonor)
    N.On("PLAYER_DEAD", function() Died() end)
    N.On("NAME_PLATE_UNIT_ADDED", function(_, unit) if type(unit) == "string" and not IsSecret(unit) then Sight(unit) end end)
    N.On("PLAYER_TARGET_CHANGED", function() Sight("target") end)
    N.On("UPDATE_MOUSEOVER_UNIT", function() Sight("mouseover") end)
    N.On("PLAYER_FOCUS_CHANGED", function() Sight("focus") end)
    N.On("UNIT_TARGET", function(_, unit)
        if type(unit) ~= "string" or IsSecret(unit) then return end
        if unit == "target" or unit == "focus" or unit:find("^nameplate") then Sight(unit) end
    end)
    -- a steady sweep: quick while fighting (to know who is on you), slow otherwise (to notice players walking into view)
    local acc = 0
    local f = CreateFrame("Frame")
    f:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        local fighting = B(UnitAffectingCombat, "player") == true
        if acc < (fighting and 0.5 or 2) then return end
        acc = 0
        local ok, err = pcall(Sweep)
        if not ok then N.ReportError("Bountyhound (sweep)", err) end
    end)
end)

function T.Report()
    N.Print("What each source has seen this session:")
    N.Print(("  combat log: %d relevant rows readable, %d hidden by the game"):format(stats.clSeen, stats.clHidden))
    N.Print(("  killing blows by you: %d, honorable-kill messages: %d (%d hidden)"):format(stats.blows, stats.honor, stats.honorHidden))
    N.Print(("  your deaths: %d with a named killer, %d with a likely killer, %d with no enemy player on you"):format(stats.deathsSure, stats.deathsLikely, stats.deathsNone))
    N.Print(("  enemy players looked at: %d"):format(stats.sights))
end
