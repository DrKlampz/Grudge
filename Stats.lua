-- Stats.lua: the lines on the Stats tab, worked out from this character's records.
local ADDON_NAME, N = ...

local function Num(n)
    n = math.floor((n or 0) + 0.5)
    local s = tostring(n)
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end
N.Num = Num

local function TopOf(tbl, n)
    local list = {}
    for k, v in pairs(tbl or {}) do list[#list + 1] = { k = k, v = v } end
    table.sort(list, function(a, b) if a.v ~= b.v then return a.v > b.v end return tostring(a.k) < tostring(b.k) end)
    local out = {}
    for i = 1, math.min(n or 5, #list) do out[i] = list[i] end
    return out
end

local function PlayerTop(s, score)
    local list = {}
    for _, p in pairs(s.players) do
        local v = score(p)
        if v and v > 0 then list[#list + 1] = { p = p, v = v } end
    end
    table.sort(list, function(a, b) if a.v ~= b.v then return a.v > b.v end return (a.p.last or 0) > (b.p.last or 0) end)
    return list
end

local function PName(p) return ("|cff%s%s|r"):format(N.ClassColor(p.class), N.Short(N.FullOf(p))) end
local function ClassLabel(token) return ("|cff%s%s|r"):format(N.ClassColor(token), token == "?" and "Unknown" or N.ClassName(token)) end

local function Ratio(a, b)
    if b == 0 then return a == 0 and "-" or (tostring(a) .. " : 0") end
    return ("%.2f"):format(a / b)
end

local function DaySum(s, days)
    local k, d = 0, 0
    local now = time()
    for i = 0, days - 1 do
        local day = s.days[date("%Y-%m-%d", now - i * 86400)]
        if day then k, d = k + day.k, d + day.d end
    end
    return k, d
end

-- a list of { head = "Section" } and { label, value, tip = { lines } }
function N.StatsLines()
    local s = N.Store()
    local out = {}
    if not s then return out end
    local t = s.totals
    local function H(text) out[#out + 1] = { head = text } end
    local function L(label, value, tip) out[#out + 1] = { label = label, value = value, tip = tip } end

    H("Kills")
    L("Kills", ("%s   (%s killing blows, %s assists)"):format(Num(t.kills), Num(t.kb), Num(math.max(0, t.kills - t.kb))))
    if t.kills > 0 then L("Killing blow rate", ("%d%%"):format(math.floor(t.kb / t.kills * 100 + 0.5))) end
    L("Kill streak now / best", ("%d / %d"):format(t.streak, t.best))
    L("Revenge kills", Num(t.rev), { "Kills of a player who had killed you before." })
    L("Giant kills", Num(t.giant), { "Kills of a player three or more levels above you." })
    L("Bully kills", Num(t.bully), { "Kills of a player ten or more levels below you." })
    if s.topVictim then L("Highest level victim", ("%s, level %d"):format(N.Short(s.topVictim.who), s.topVictim.level)) end
    local fav = PlayerTop(s, function(p) return p.k end)
    if fav[1] then
        local tip = { "Most killed:" }
        for i = 1, math.min(8, #fav) do tip[#tip + 1] = ("%s  %d"):format(N.Short(N.FullOf(fav[i].p)), fav[i].v) end
        L("Favorite victim", ("%s  (%d kills)"):format(PName(fav[1].p), fav[1].v), tip)
    else
        L("Favorite victim", "nobody yet")
    end
    local ck = TopOf(s.byClassK, 9)
    if ck[1] then
        local tip = { "Kills by class:" }
        for _, e in ipairs(ck) do tip[#tip + 1] = ("%s  %d"):format(e.k == "?" and "Unknown" or N.ClassName(e.k), e.v) end
        L("Most killed class", ("%s  (%d)"):format(ClassLabel(ck[1].k), ck[1].v), tip)
    end
    local zk = TopOf(s.byZoneK, 8)
    if zk[1] then
        local tip = { "Kills by zone:" }
        for _, e in ipairs(zk) do tip[#tip + 1] = ("%s  %d"):format(e.k, e.v) end
        L("Best hunting ground", ("%s  (%d)"):format(zk[1].k, zk[1].v), tip)
    end

    local w = s.where
    if w and (w.wk + w.bk > 0) then
        L("Kills: world / battlegrounds", ("%d / %d"):format(w.wk, w.bk), { "Open-world kills versus kills inside battlegrounds and arenas." })
    end
    local gk = TopOf(s.byGuildK, 8)
    if gk[1] then
        local tip = { "Kills by guild:" }
        for _, e in ipairs(gk) do tip[#tip + 1] = ("<%s>  %d"):format(e.k, e.v) end
        L("Most killed guild", ("<%s>  (%d)"):format(gk[1].k, gk[1].v), tip)
    end
    local rk = TopOf(s.byRaceK, 9)
    if rk[1] then
        local tip = { "Kills by race:" }
        for _, e in ipairs(rk) do tip[#tip + 1] = ("%s  %d"):format(e.k, e.v) end
        L("Most killed race", ("%s  (%d)"):format(rk[1].k, rk[1].v), tip)
    end

    H("Deaths")
    L("Deaths", ("%s   (%s likely)"):format(Num(t.deaths), Num(t.likely)))
    L("Kill / death ratio", Ratio(t.kills, t.deaths))
    L("Death streak worst", tostring(t.worst), { "Most deaths in a row without a kill in between." })
    L("Ganked deaths", Num(t.ganked), { "Deaths where three or more enemy players were hitting you." })
    local nem = PlayerTop(s, N.Deaths)
    if nem[1] then
        local tip = { "Killed you most:" }
        for i = 1, math.min(8, #nem) do tip[#tip + 1] = ("%s  %d"):format(N.Short(N.FullOf(nem[i].p)), nem[i].v) end
        L("Archnemesis", ("%s  (%d deaths)"):format(PName(nem[1].p), nem[1].v), tip)
    else
        L("Archnemesis", "nobody yet")
    end
    local cd = TopOf(s.byClassD, 9)
    if cd[1] then
        local tip = { "Deaths by killer's class:" }
        for _, e in ipairs(cd) do tip[#tip + 1] = ("%s  %d"):format(e.k == "?" and "Unknown" or N.ClassName(e.k), e.v) end
        L("Class that kills you most", ("%s  (%d)"):format(ClassLabel(cd[1].k), cd[1].v), tip)
    end
    local zd = TopOf(s.byZoneD, 8)
    if zd[1] then
        local tip = { "Deaths by zone:" }
        for _, e in ipairs(zd) do tip[#tip + 1] = ("%s  %d"):format(e.k, e.v) end
        L("Deadliest zone", ("%s  (%d)"):format(zd[1].k, zd[1].v), tip)
    end

    if w and (w.wd + w.bd > 0) then
        L("Deaths: world / battlegrounds", ("%d / %d"):format(w.wd, w.bd), { "Open-world deaths versus deaths inside battlegrounds and arenas." })
    end
    local gd = TopOf(s.byGuildD, 8)
    if gd[1] then
        local tip = { "Deaths by killer's guild:" }
        for _, e in ipairs(gd) do tip[#tip + 1] = ("<%s>  %d"):format(e.k, e.v) end
        L("Guild that kills you most", ("<%s>  (%d)"):format(gd[1].k, gd[1].v), tip)
    end
    local rd = TopOf(s.byRaceD, 9)
    if rd[1] then
        local tip = { "Deaths by killer's race:" }
        for _, e in ipairs(rd) do tip[#tip + 1] = ("%s  %d"):format(e.k, e.v) end
        L("Race that kills you most", ("%s  (%d)"):format(rd[1].k, rd[1].v), tip)
    end

    H("Recently")
    local k1, d1 = DaySum(s, 1)
    local k7, d7 = DaySum(s, 7)
    L("Today", ("%d kills, %d deaths"):format(k1, d1))
    L("Last 7 days", ("%d kills, %d deaths"):format(k7, d7))
    local lk, ld
    for _, e in ipairs(s.log) do
        if e.kind == "kill" and not lk then lk = e end
        if e.kind == "death" and not ld then ld = e end
    end
    L("Last kill", lk and ("%s, %s"):format(N.Short(lk.who), N.Ago(lk.t)) or "none yet")
    L("Last death", ld and ("%s, %s"):format(N.Short(ld.who), N.Ago(ld.t)) or "none yet")

    H("Damage")
    L("Damage you did to enemy players", Num(t.dmgDone))
    L("Damage enemy players did to you", Num(t.dmgTaken))
    local dd = PlayerTop(s, function(p) return p.dd end)
    if dd[1] then L("Most damage dealt to", ("%s  (%s)"):format(PName(dd[1].p), Num(dd[1].v))) end
    local dt = PlayerTop(s, function(p) return p.dt end)
    if dt[1] then L("Most damage taken from", ("%s  (%s)"):format(PName(dt[1].p), Num(dt[1].v))) end
    if s.bigDone then L("Biggest hit you landed", ("%s%s on %s"):format(Num(s.bigDone.amount), s.bigDone.spell and (" (" .. s.bigDone.spell .. ")") or "", N.Short(s.bigDone.who))) end
    if s.bigTaken then L("Biggest hit you took", ("%s%s from %s"):format(Num(s.bigTaken.amount), s.bigTaken.spell and (" (" .. s.bigTaken.spell .. ")") or "", N.Short(s.bigTaken.who))) end

    H("Healing")
    L("Healing you did", Num(t.healDone))
    L("Healing you received", Num(t.healTaken))
    local by, to = {}, {}
    for _, f in pairs(s.friends) do
        if f.by > 0 then by[#by + 1] = f end
        if f.to > 0 then to[#to + 1] = f end
    end
    table.sort(by, function(a, b) return a.by > b.by end)
    table.sort(to, function(a, b) return a.to > b.to end)
    if by[1] then
        local tip = { "Healed you most:" }
        for i = 1, math.min(8, #by) do tip[#tip + 1] = ("%s  %s"):format(N.Short(N.FullOf(by[i])), Num(by[i].by)) end
        L("Healed by most", ("%s  (%s)"):format(N.Short(N.FullOf(by[1])), Num(by[1].by)), tip)
    end
    if to[1] then
        local tip = { "You healed most:" }
        for i = 1, math.min(8, #to) do tip[#tip + 1] = ("%s  %s"):format(N.Short(N.FullOf(to[i])), Num(to[i].to)) end
        L("You healed most", ("%s  (%s)"):format(N.Short(N.FullOf(to[1])), Num(to[1].to)), tip)
    end
    if s.bigHealDone then L("Biggest heal you cast", ("%s%s on %s"):format(Num(s.bigHealDone.amount), s.bigHealDone.spell and (" (" .. s.bigHealDone.spell .. ")") or "", N.Short(s.bigHealDone.who))) end
    if s.bigHealTaken then L("Biggest heal you got", ("%s%s from %s"):format(Num(s.bigHealTaken.amount), s.bigHealTaken.spell and (" (" .. s.bigHealTaken.spell .. ")") or "", N.Short(s.bigHealTaken.who))) end
    return out
end
