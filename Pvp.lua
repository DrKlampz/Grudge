-- Wrath: the rest of PvP. Battleground and arena results (and your kills, deaths and honor in each), honor and honorable
-- kills by day, duels, multi-kills, and flag captures. Everything lands on the Stats tab under "PvP".
local ADDON_NAME, N = ...
local P = {}
N.PvP = P

local floor = math.floor
local function IsSecret(v) return N.IsSecret(v) end
local function Str(v) return type(v) == "string" and not IsSecret(v) and v or nil end

N.DEFAULTS.pvpTrack = true       -- keep battleground, arena, duel and honor records
N.DEFAULTS.multiKill = true      -- announce double kills, triple kills and so on
N.DEFAULTS.multiKillSound = true
N.DEFAULTS.multiWindow = 15      -- seconds allowed between kills for them to count as a chain

local function Rec()
    local s = N.Store()
    if not s then return nil end
    s.pvp = s.pvp or {}
    local p = s.pvp
    p.bg = p.bg or {}                 -- [map] = { w, l, d, k, kb, deaths, honor, secs, flags, returns }
    p.matches = p.matches or {}       -- newest first
    p.honorDays = p.honorDays or {}   -- ["2026-12-14"] = honor points
    p.honor = p.honor or 0
    p.duel = p.duel or { w = 0, l = 0 }
    p.foes = p.foes or {}             -- [name] = { w, l }
    p.multi = p.multi or {}           -- [chain length] = times
    p.best = p.best or 0
    p.flags = p.flags or { cap = 0, ret = 0 }
    return p
end

local function Totals()
    local s = N.Store()
    return s and s.totals or {}
end

local function MyName() local ok, n = pcall(UnitName, "player") return ok and Str(n) or nil end

---------------------------------------------------------------------------
-- Honor
---------------------------------------------------------------------------
local function OnHonorGain(_, msg)
    if not (N.db and N.db.pvpTrack) then return end
    msg = Str(msg)
    if not msg then return end
    local n = tonumber(msg:match("Estimated Honor Points:%s*(%d+)")) or tonumber(msg:match("(%d+) [Hh]onor"))
    if not n or n <= 0 then return end
    local p = Rec()
    if not p then return end
    p.honor = p.honor + n
    local d = date("%Y-%m-%d")
    p.honorDays[d] = (p.honorDays[d] or 0) + n
    local keys = {}
    for k in pairs(p.honorDays) do keys[#keys + 1] = k end
    table.sort(keys)
    while #keys > 30 do p.honorDays[table.remove(keys, 1)] = nil end
    if P.cur then P.cur.honor = (P.cur.honor or 0) + n end
end

---------------------------------------------------------------------------
-- Battlegrounds and arenas
---------------------------------------------------------------------------
local function Snap()
    local t = Totals()
    return { k = t.kills or 0, kb = t.kb or 0, d = t.deaths or 0 }
end

local function MySide()
    local f = UnitFactionGroup and UnitFactionGroup("player")
    if f == "Horde" then return 0 elseif f == "Alliance" then return 1 end
end

local function Finish(outcome)
    local cur = P.cur
    if not cur or cur.done then return end
    cur.done = true
    local p = Rec()
    local now = Snap()
    if not p then return end
    local b = p.bg[cur.map]
    if not b then b = { w = 0, l = 0, d = 0, left = 0, k = 0, kb = 0, deaths = 0, honor = 0, secs = 0, flags = 0, returns = 0 } p.bg[cur.map] = b end
    local k, kb, d = now.k - cur.k0, now.kb - cur.kb0, now.d - cur.d0
    local secs = math.max(0, time() - cur.t0)
    if outcome == "win" then b.w = b.w + 1 elseif outcome == "loss" then b.l = b.l + 1 elseif outcome == "draw" then b.d = b.d + 1 else b.left = (b.left or 0) + 1 end
    b.k, b.kb, b.deaths = b.k + k, b.kb + kb, b.deaths + d
    b.honor, b.secs = b.honor + (cur.honor or 0), b.secs + secs
    b.flags, b.returns = (b.flags or 0) + (cur.flags or 0), (b.returns or 0) + (cur.returns or 0)
    table.insert(p.matches, 1, { map = cur.map, kind = cur.kind, result = outcome, t = time(), k = k, d = d, honor = cur.honor or 0, secs = secs })
    while #p.matches > 30 do table.remove(p.matches) end
    if N.db.pvpTrack and outcome ~= "left" then
        N.Print(("%s: %s. %d kills, %d deaths, %d honor, %d min."):format(cur.map,
            outcome == "win" and "|cff40c040Victory|r" or outcome == "loss" and "|cffff6060Defeat|r" or "Draw", k, d, cur.honor or 0, floor(secs / 60 + 0.5)))
    end
    N.Fire("recorded")
end

local function Winner()
    local w
    if C_PvP and C_PvP.GetActiveMatchWinner then
        local ok, v = pcall(C_PvP.GetActiveMatchWinner)
        if ok and type(v) == "number" and not IsSecret(v) then w = v end
    end
    if w == nil and GetBattlefieldWinner then
        local ok, v = pcall(GetBattlefieldWinner)
        if ok and type(v) == "number" and not IsSecret(v) then w = v end
    end
    return w
end

local function Decide(winner)
    local cur = P.cur
    if not cur or cur.done or winner == nil then return end
    local mine = MySide()
    if cur.kind == "arena" and GetBattlefieldArenaFaction then
        local ok, v = pcall(GetBattlefieldArenaFaction)
        if ok and type(v) == "number" and not IsSecret(v) then mine = v end
    end
    if winner == 255 or winner < 0 then Finish("draw") return end
    if mine == nil then return end
    Finish(winner == mine and "win" or "loss")
end

local function Where()
    local ok, inst, kind = pcall(IsInInstance)
    if not ok or IsSecret(kind) then return nil end
    if kind == "pvp" or kind == "arena" then
        local name = N.Zone()
        local ok2, nm = pcall(GetInstanceInfo)
        if ok2 and Str(nm) and nm ~= "" then name = nm end
        return kind, name
    end
end

local function CheckPlace()
    if not (N.db and N.db.pvpTrack) then return end
    local kind, map = Where()
    if kind then
        if not P.cur or P.cur.done or P.cur.map ~= map then
            if P.cur and not P.cur.done then Finish("left") end
            local n = Snap()
            P.cur = { kind = kind, map = map or "?", t0 = time(), k0 = n.k, kb0 = n.kb, d0 = n.d, honor = 0, flags = 0, returns = 0 }
        end
    elseif P.cur then
        if not P.cur.done then Decide(Winner()) end
        if not P.cur.done then Finish("left") end
        P.cur = nil
    end
end

local function OnScore()
    if P.cur and not P.cur.done then Decide(Winner()) end
end

local function OnBGSystem(_, msg)
    msg = Str(msg)
    if not (msg and P.cur and N.db and N.db.pvpTrack) then return end
    local me = MyName()
    -- the winner is announced in a line like "The Alliance wins!"
    if not P.cur.done then
        if msg:find("Horde wins", 1, true) or msg:find("The Horde win", 1, true) then Decide(0)
        elseif msg:find("Alliance wins", 1, true) or msg:find("The Alliance win", 1, true) then Decide(1) end
    end
    if me then
        local who = msg:match("^(.-) captured the")
        if who == me then
            P.cur.flags = (P.cur.flags or 0) + 1
            local p = Rec() if p then p.flags.cap = p.flags.cap + 1 end
        end
        who = msg:match("^The .- flag was returned to its base by (.-)!") or msg:match("returned by (.-)!")
        if who == me then
            P.cur.returns = (P.cur.returns or 0) + 1
            local p = Rec() if p then p.flags.ret = p.flags.ret + 1 end
        end
    end
end

---------------------------------------------------------------------------
-- Duels
---------------------------------------------------------------------------
local function OnSystem(_, msg)
    if not (N.db and N.db.pvpTrack) then return end
    msg = Str(msg)
    if not msg or not msg:find("duel", 1, true) then return end
    local me = MyName()
    if not me then return end
    local winner, loser
    local a, b = msg:match("^(.-) has defeated (.-) in a duel")
    if a and b then winner, loser = a, b end
    if not winner then
        a, b = msg:match("^(.-) has fled from (.-) in a duel")
        if a and b then winner, loser = b, a end      -- the one who fled loses
    end
    if not winner or (winner ~= me and loser ~= me) then return end
    local foe = winner == me and loser or winner
    local p = Rec()
    if not p then return end
    local f = p.foes[foe] or { w = 0, l = 0 }
    p.foes[foe] = f
    if winner == me then p.duel.w = p.duel.w + 1 f.w = f.w + 1 else p.duel.l = p.duel.l + 1 f.l = f.l + 1 end
    N.Print(("Duel %s against %s."):format(winner == me and "|cff40c040won|r" or "|cffff6060lost|r", foe))
    N.Fire("recorded")
end

---------------------------------------------------------------------------
-- Multi-kills
---------------------------------------------------------------------------
local NAMES = { [2] = "DOUBLE KILL", [3] = "TRIPLE KILL", [4] = "MULTI KILL", [5] = "MEGA KILL", [6] = "ULTRA KILL", [7] = "MONSTER KILL" }
local chain, lastT = 0, -100

local function OnKill(kind, who)
    if kind ~= "kill" or not (N.db and N.db.pvpTrack) then return end
    local now = GetTime()
    if now - lastT <= (N.db.multiWindow or 15) then chain = chain + 1 else chain = 1 end
    lastT = now
    if chain < 2 then return end
    local p = Rec()
    if p then
        p.multi[chain] = (p.multi[chain] or 0) + 1
        if p.multi[chain - 1] and p.multi[chain - 1] > 0 and chain > 2 then p.multi[chain - 1] = p.multi[chain - 1] - 1 end
        if chain > p.best then p.best = chain end
    end
    if N.db.multiKill then
        local text = NAMES[math.min(chain, 7)] .. (chain > 7 and (" x" .. chain) or "")
        if N.Alert and N.Alert.Banner and N.db.alertBanner then
            local spaced = (text:gsub("(.)", "%1 ")):gsub("%s+$", "")
            N.Alert.Banner("|cffd9534f" .. spaced .. "|r", ("%d kills in a row"):format(chain), "")
        end
        N.Print("|cffffd140" .. text .. "|r (" .. chain .. " kills in a row)")
        if N.db.multiKillSound and N.Alert and N.Alert.Play then N.Alert.Play() end
    end
end

---------------------------------------------------------------------------
-- Stats tab
---------------------------------------------------------------------------
local function Num(n) n = floor(tonumber(n) or 0) return tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "") end

function P.Lines(out)
    local p = Rec()
    if not p then return end
    local function H(t) out[#out + 1] = { head = t } end
    local function L(l, v, tip) out[#out + 1] = { label = l, value = v, tip = tip } end
    H("PvP")
    local W, Lo, D = 0, 0, 0
    local maps = {}
    for map, b in pairs(p.bg) do
        W, Lo, D = W + b.w, Lo + b.l, D + b.d
        maps[#maps + 1] = { map = map, b = b }
    end
    table.sort(maps, function(a, b) return (a.b.w + a.b.l + a.b.d) > (b.b.w + b.b.l + b.b.d) end)
    local games = W + Lo + D
    if games > 0 then
        local tip = { "By battleground or arena:" }
        for _, m in ipairs(maps) do
            tip[#tip + 1] = ("%s  %d-%d%s   %d kills, %d deaths, %s honor"):format(m.map, m.b.w, m.b.l, m.b.d > 0 and ("-" .. m.b.d) or "", m.b.k, m.b.deaths, Num(m.b.honor))
        end
        L("Battleground record", ("%d won, %d lost%s  (%d%% wins)"):format(W, Lo, D > 0 and (", " .. D .. " drawn") or "", floor(W / math.max(1, W + Lo) * 100 + 0.5)), tip)
        local bestMap, bestRate
        for _, m in ipairs(maps) do
            local g = m.b.w + m.b.l
            if g >= 2 then
                local r = m.b.w / g
                if not bestRate or r > bestRate then bestMap, bestRate = m.map, r end
            end
        end
        if bestMap then L("Best battleground", ("%s  (%d%% wins)"):format(bestMap, floor(bestRate * 100 + 0.5))) end
    else
        L("Battleground record", "no finished matches yet")
    end
    if p.matches[1] then
        local tip = { "Recent matches:" }
        for i = 1, math.min(10, #p.matches) do
            local m = p.matches[i]
            tip[#tip + 1] = ("%s  %s  %d kills, %d deaths, %s"):format(m.map, m.result, m.k, m.d, N.Ago and N.Ago(m.t) or "")
        end
        local m = p.matches[1]
        L("Last match", ("%s: %s"):format(m.map, m.result), tip)
    end
    local today = p.honorDays[date("%Y-%m-%d")] or 0
    local week = 0
    for i = 0, 6 do week = week + (p.honorDays[date("%Y-%m-%d", time() - i * 86400)] or 0) end
    L("Honor", ("%s today, %s this week, %s recorded"):format(Num(today), Num(week), Num(p.honor)))
    if p.flags.cap > 0 or p.flags.ret > 0 then L("Flags", ("%d captured, %d returned"):format(p.flags.cap, p.flags.ret)) end
    local dg = p.duel.w + p.duel.l
    if dg > 0 then
        local best, bestN
        local tip = { "Duels by opponent:" }
        local foes = {}
        for n, f in pairs(p.foes) do foes[#foes + 1] = { n = n, f = f } end
        table.sort(foes, function(a, b) return (a.f.w + a.f.l) > (b.f.w + b.f.l) end)
        for i = 1, math.min(8, #foes) do tip[#tip + 1] = ("%s  %d-%d"):format(foes[i].n, foes[i].f.w, foes[i].f.l) end
        L("Duels", ("%d won, %d lost"):format(p.duel.w, p.duel.l), tip)
    end
    if p.best >= 2 then
        local tip = { "Multi-kills (kills within " .. (N.db.multiWindow or 15) .. " seconds of each other):" }
        for n = 2, 7 do if (p.multi[n] or 0) > 0 then tip[#tip + 1] = ("%s  %d"):format(NAMES[n], p.multi[n]) end end
        L("Best multi-kill", ("%d in a row"):format(p.best), tip)
    end
end

local baseLines
N.AddHook("loaded", function()
    if not baseLines and N.StatsLines then
        baseLines = N.StatsLines
        N.StatsLines = function()
            local out = baseLines()
            local ok, err = pcall(P.Lines, out)
            if not ok then N.ReportError("Wrath (PvP lines)", err) end
            return out
        end
    end
    N.AddHook("recorded", function(kind, pl, entry)
        if kind == "kill" and pl then OnKill("kill", pl) end
    end)
end)

N.On("PLAYER_ENTERING_WORLD", function() CheckPlace() end)
N.On("ZONE_CHANGED_NEW_AREA", function() CheckPlace() end)
N.On("UPDATE_BATTLEFIELD_STATUS", OnScore)
N.On("UPDATE_BATTLEFIELD_SCORE", OnScore)
N.On("PVP_MATCH_COMPLETE", function(_, winner)
    if type(winner) == "number" and not IsSecret(winner) then Decide(winner) else OnScore() end
end)
N.On("CHAT_MSG_BG_SYSTEM_NEUTRAL", OnBGSystem)
N.On("CHAT_MSG_BG_SYSTEM_HORDE", OnBGSystem)
N.On("CHAT_MSG_BG_SYSTEM_ALLIANCE", OnBGSystem)
N.On("CHAT_MSG_SYSTEM", OnSystem)
N.On("CHAT_MSG_COMBAT_HONOR_GAIN", OnHonorGain)
