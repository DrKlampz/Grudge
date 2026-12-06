-- Track.lua: finds out who you kill and who kills you, and notices listed players coming into view.
--
-- This client does not let add-ons read the raw combat log, so four plain sources are used and each fills in for the others:
--   1. the kill event (your killing blows) and the honorable-kill message in chat (every kill you take part in)
--   2. the combat chat lines (who hit you, whom you hit, who healed you, whom you healed), with amounts
--   3. enemy players you can see (target, mouseover, nameplates) and whether they are on you; when nobody was seen
--      hitting you, the enemy who was clearly on you is recorded as a "likely" killer
--   4. your own death
local ADDON_NAME, N = ...
local T = {}
N.Track = T

local HIT_WINDOW, ENGAGE_WINDOW = 8, 12

local stats = { honor = 0, honorHidden = 0, blows = 0, blowsHidden = 0, chatTaken = 0, chatDone = 0, chatHeal = 0, chatHidden = 0,
    chatSkipped = 0, deathsSure = 0, deathsLikely = 0, deathsNone = 0, sights = 0 }
T.stats = stats

local hitMe, engaged, lastUpd, visible = {}, {}, {}, {}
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

-- class, level, guild, race and exact name of a visible unit
local function Info(unit)
    local info = {}
    local ok, _, token = pcall(UnitClass, unit)
    if ok and type(token) == "string" and not IsSecret(token) then info.class = token end
    local lvl = B(UnitLevel, unit)
    if type(lvl) == "number" then info.level = lvl end
    local g = B(GetGuildInfo, unit)
    if type(g) == "string" and g ~= "" then info.guild = g end
    local okr, rc = pcall(UnitRace, unit)
    if okr and type(rc) == "string" and not IsSecret(rc) then info.race = rc end
    local full = N.UnitFull(unit)
    if full then info.name = full:match("^([^%-]+)") end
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
T.Info, T.InfoByName = Info, InfoByName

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
    visible[key] = now

    -- is this enemy on you right now? (strength 2: it targets you and is fighting; 1: it is your target and fighting)
    if B(UnitAffectingCombat, unit) == true then
        local onMe = B(UnitIsUnit, unit .. "target", "player") == true
        if onMe or unit == "target" then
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

local function Sweep()
    for _, u in ipairs(UNITS) do Sight(u) end
end
T.Sweep = Sweep

---------------------------------------------------------------------------
-- Deaths
---------------------------------------------------------------------------
local lastDied = -100
local function Died()
    if not (N.db and N.db.trackDeaths) then return end
    local now = GetTime()
    if now - lastDied < 5 then return end
    lastDied = now
    Sweep()
    local best, n = nil, 0
    for _, h in pairs(hitMe) do
        if now - h.t <= HIT_WINDOW then
            n = n + 1
            if not best or h.t > best.t then best = h end
        end
    end
    if best then
        stats.deathsSure = stats.deathsSure + 1
        N.RecordDeath(best.full, true, InfoByName(best.full), n)
    else
        local pick
        for _, e in pairs(engaged) do
            if now - e.t <= ENGAGE_WINDOW then
                if not pick or e.s > pick.s or (e.s == pick.s and e.t > pick.t) then pick = e end
            end
        end
        if pick then
            stats.deathsLikely = stats.deathsLikely + 1
            N.RecordDeath(pick.full, false, InfoByName(pick.full), 1)
        else
            stats.deathsNone = stats.deathsNone + 1
            N.Debug("you died and no enemy player was on you; not recorded")
        end
    end
    hitMe, engaged = {}, {}
end
T.Died = Died

---------------------------------------------------------------------------
-- Kills
---------------------------------------------------------------------------
-- the kill event: (attackerGUID, victimGUID). Only your own killing blows on players count.
local function OnPartyKill(_, attacker, victim)
    if not (N.db and N.db.trackKills) then return end
    if IsSecret(attacker) or IsSecret(victim) or type(attacker) ~= "string" or type(victim) ~= "string" then
        stats.blowsHidden = stats.blowsHidden + 1
        return
    end
    if not myGUID then myGUID = B(UnitGUID, "player") end
    if attacker ~= myGUID or not victim:find("^Player%-") then return end
    local ok, _, class, _, race, _, name, realm = pcall(GetPlayerInfoByGUID, victim)
    if not ok then return end
    local nm, rl = N.JoinName(name, realm)
    local full = nm and N.Full(nm, rl)
    if not full then return end
    stats.blows = stats.blows + 1
    local info = InfoByName(full) or {}
    if type(class) == "string" and not IsSecret(class) then info.class = info.class or class end
    N.RecordKill(full, "blow", info)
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
-- Combat chat lines: damage and healing. English wording; each pattern lists what its captures are.
---------------------------------------------------------------------------
local TAKEN = {      -- an enemy player hurt you
    { "^(.+)'s (.-) hits you for (%d+)", "w", "s", "a" },
    { "^(.+)'s (.-) crits you for (%d+)", "w", "s", "a" },
    { "^(.+) hits you for (%d+)", "w", "a" },
    { "^(.+) crits you for (%d+)", "w", "a" },
    { "^You suffer (%d+) .-damage from (.+)'s (.-)%.$", "a", "w", "s" },
    { "^(.+)'s (.-) causes you (%d+)", "w", "s", "a" },
}
local DONE = {       -- you hurt someone
    { "^Your (.-) hits (.+) for (%d+)", "s", "w", "a" },
    { "^Your (.-) crits (.+) for (%d+)", "s", "w", "a" },
    { "^You hit (.+) for (%d+)", "w", "a" },
    { "^You crit (.+) for (%d+)", "w", "a" },
    { "^(.+) suffers (%d+) .-damage from your (.-)%.$", "w", "a", "s" },
}
local HEAL_TAKEN = { -- someone healed you
    { "^(.+)'s (.-) critically heals you for (%d+)", "w", "s", "a" },
    { "^(.+)'s (.-) heals you for (%d+)", "w", "s", "a" },
    { "^You gain (%d+) health from (.+)'s (.-)%.$", "a", "w", "s" },
}
local HEAL_DONE = {  -- you healed someone
    { "^Your (.-) critically heals (.+) for (%d+)", "s", "w", "a" },
    { "^Your (.-) heals (.+) for (%d+)", "s", "w", "a" },
    { "^(.+) gains (%d+) health from your (.-)%.$", "w", "a", "s" },
}

local function Try(list, msg)
    for _, e in ipairs(list) do
        local c = { msg:match(e[1]) }
        if c[1] ~= nil then
            local r = {}
            for i = 2, #e do r[e[i]] = c[i - 1] end
            local amt = tonumber(r.a)
            if amt then return r.w, r.s, amt end
        end
    end
end

local function IsYou(name) return name == "you" or name == "You" or name == "yourself" end

local TAKEN_EVENTS = { "CHAT_MSG_COMBAT_HOSTILEPLAYER_HITS", "CHAT_MSG_SPELL_HOSTILEPLAYER_DAMAGE", "CHAT_MSG_SPELL_PERIODIC_HOSTILEPLAYER_DAMAGE" }
local DONE_EVENTS = { "CHAT_MSG_COMBAT_SELF_HITS", "CHAT_MSG_SPELL_SELF_DAMAGE", "CHAT_MSG_SPELL_PERIODIC_HOSTILEPLAYER_DAMAGE" }
local HEAL_EVENTS = { "CHAT_MSG_SPELL_SELF_BUFF", "CHAT_MSG_SPELL_FRIENDLYPLAYER_BUFF", "CHAT_MSG_SPELL_PARTY_BUFF",
    "CHAT_MSG_SPELL_PERIODIC_SELF_BUFFS", "CHAT_MSG_SPELL_PERIODIC_FRIENDLYPLAYER_BUFFS", "CHAT_MSG_SPELL_PERIODIC_PARTY_BUFFS" }

local function EnemyByName(name)
    local full = N.Full(name)
    if not full then return nil end
    local t = visible[N.Key(full)]
    if t and GetTime() - t < 15 then return full end
    return nil
end

local function OnTaken(msg)
    local who, spell, amt = Try(TAKEN, msg)
    if not who or IsYou(who) then return false end
    local full = N.Full(who)
    if not full then return false end
    stats.chatTaken = stats.chatTaken + 1
    local key = N.Key(full)
    local h = hitMe[key]
    if not h then h = { full = full } hitMe[key] = h end
    h.t = GetTime()
    N.RecordDamage(full, amt, spell, "taken")
    return true
end

local function OnDone(msg)
    local who, spell, amt = Try(DONE, msg)
    if not who or IsYou(who) then return false end
    local full = EnemyByName(who)
    if not full then stats.chatSkipped = stats.chatSkipped + 1 return true end
    stats.chatDone = stats.chatDone + 1
    N.RecordDamage(full, amt, spell, "done")
    return true
end

local function OnHeal(msg)
    local who, spell, amt = Try(HEAL_TAKEN, msg)
    if who and not IsYou(who) then
        local full = N.Full(who)
        if full then stats.chatHeal = stats.chatHeal + 1 N.RecordHeal(full, amt, spell, "taken") end
        return
    end
    who, spell, amt = Try(HEAL_DONE, msg)
    if who and not IsYou(who) then
        local full = N.Full(who)
        if full then stats.chatHeal = stats.chatHeal + 1 N.RecordHeal(full, amt, spell, "done") end
    end
end

local function Chat(kind)
    return function(_, msg)
        if msg == nil then return end
        if IsSecret(msg) or type(msg) ~= "string" then stats.chatHidden = stats.chatHidden + 1 return end
        if kind == "heal" then OnHeal(msg)
        else
            -- the periodic line comes through both lists; try the one that matches
            if not OnTaken(msg) then OnDone(msg) end
        end
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
N.AddHook("loaded", function()
    N.On("PLAYER_ENTERING_WORLD", function() myGUID = B(UnitGUID, "player") N.ResetStoreCache() N.Store() end)
    N.On("PLAYER_LOGIN", function() N.ResetStoreCache() N.Store() end)
    N.On("PARTY_KILL", OnPartyKill)
    N.On("CHAT_MSG_COMBAT_HONOR_GAIN", OnHonor)
    N.On("PLAYER_DEAD", function() Died() end)
    local dmg, seen = Chat("damage"), {}
    for _, ev in ipairs(TAKEN_EVENTS) do if not seen[ev] then seen[ev] = true N.On(ev, dmg) end end
    for _, ev in ipairs(DONE_EVENTS) do if not seen[ev] then seen[ev] = true N.On(ev, dmg) end end
    local heal = Chat("heal")
    for _, ev in ipairs(HEAL_EVENTS) do N.On(ev, heal) end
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
        if not ok then N.ReportError("Grudge (sweep)", err) end
    end)
end)

function T.Report()
    N.Print("What each source has seen this session:")
    N.Print(("  your killing blows (kill event): %d, hidden by the game: %d"):format(stats.blows, stats.blowsHidden))
    N.Print(("  honorable-kill messages: %d (%d hidden)"):format(stats.honor, stats.honorHidden))
    N.Print(("  combat chat lines read: %d hits on you, %d hits by you, %d heals (%d hidden by the game)"):format(stats.chatTaken, stats.chatDone, stats.chatHeal, stats.chatHidden))
    N.Print(("  your deaths: %d with a named killer, %d with a likely killer, %d with no enemy player on you"):format(stats.deathsSure, stats.deathsLikely, stats.deathsNone))
    N.Print(("  enemy players looked at: %d"):format(stats.sights))
end
