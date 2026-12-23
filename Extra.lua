-- Wrath extras: more alerts and tools. A listed player attacking you, being outnumbered, enemy guilds on the list, a recap of
-- what killed you, announcing your kills, telling your guild where an enemy is, and marking listed players.
local ADDON_NAME, N = ...
local X = {}
N.Extra = X

local floor = math.floor
local function IsSecret(v) return N.IsSecret(v) end
local function B(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a = pcall(fn, ...)
    if not ok or IsSecret(a) then return nil end
    return a
end

N.DEFAULTS.attackAlert = true      -- warn when a listed player starts hitting you
N.DEFAULTS.crowdAlert = 3          -- warn when this many enemy players are in view (0 = never)
N.DEFAULTS.guildAlert = true       -- warn about players from guilds on your enemy guild list
N.DEFAULTS.guilds = {}             -- [lowercase guild] = guild name
N.DEFAULTS.deathRecap = true       -- after you die, say what hurt you most
N.DEFAULTS.announce = "OFF"        -- say your kills in chat: OFF, SAY, PARTY, GUILD
N.DEFAULTS.markListed = false      -- put a skull on a listed player when you target them

local function Banner(top, name, sub)
    if N.db.alertBanner and N.Alert and N.Alert.Banner then N.Alert.Banner("|cffd9534f" .. top .. "|r", name, sub or "") end
    if N.db.alertSound and N.Alert and N.Alert.Play then N.Alert.Play() end
end

local function Spaced(text) return (text:gsub("(.)", "%1 ")):gsub("%s+$", "") end
local function Quiet() return N.InPvPInstance() and not N.db.alertInPvP end

---------------------------------------------------------------------------
-- Damage taken: a listed player attacking you, and the recap after you die
---------------------------------------------------------------------------
local recent = {}          -- newest last: { who, amount, spell, t }
local attackAt = {}

local baseDamage
local function WrapDamage()
    if baseDamage or not N.RecordDamage then return end
    baseDamage = N.RecordDamage
    N.RecordDamage = function(full, amount, spell, dir, ...)
        local ret = baseDamage(full, amount, spell, dir, ...)
        if dir == "taken" and full and type(amount) == "number" then
            local now = GetTime()
            recent[#recent + 1] = { who = full, a = amount, s = spell, t = now }
            while #recent > 80 or (recent[1] and now - recent[1].t > 12) do table.remove(recent, 1) end
            if N.db.attackAlert and not Quiet() then
                local p = N.Get(full)
                local key = N.Key(full)
                if p and p.list and (not attackAt[key] or now - attackAt[key] > 45) then
                    attackAt[key] = now
                    local c = ("|cff%s%s|r"):format(N.ClassColor(p.class), N.Short(full))
                    Banner(Spaced("ATTACKED"), c, "a hit-list player is hitting you")
                    N.Print(c .. " (hit list) is attacking you.")
                end
            end
        end
        return ret
    end
end

local baseDeath
local function WrapDeath()
    if baseDeath or not N.RecordDeath then return end
    baseDeath = N.RecordDeath
    N.RecordDeath = function(...)
        local ret = baseDeath(...)
        if N.db.deathRecap then
            local now, by, total = GetTime(), {}, 0
            for _, e in ipairs(recent) do
                if now - e.t <= 12 then
                    local b = by[e.who] or { who = e.who, a = 0, big = 0 }
                    by[e.who] = b
                    b.a = b.a + e.a
                    if e.a > b.big then b.big, b.spell = e.a, e.s end
                    total = total + e.a
                end
            end
            local list = {}
            for _, b in pairs(by) do list[#list + 1] = b end
            table.sort(list, function(a, b) return a.a > b.a end)
            if #list > 0 then
                local parts = {}
                for i = 1, math.min(3, #list) do
                    parts[#parts + 1] = ("%s %d%s"):format(N.Short(list[i].who), list[i].a, list[i].spell and (" (" .. list[i].spell .. ")") or "")
                end
                N.Print(("Death recap: %d damage from %d player%s in the last 12 seconds: %s"):format(total, #list, #list == 1 and "" or "s", table.concat(parts, ", ")))
            end
            recent = {}
        end
        return ret
    end
end

---------------------------------------------------------------------------
-- Outnumbered
---------------------------------------------------------------------------
local lastCrowd = -100
local function CountEnemies()
    local n = 0
    local mine = N.MyFaction()
    for i = 1, 40 do
        local u = "nameplate" .. i
        if B(UnitExists, u) and B(UnitIsPlayer, u) == true and B(UnitIsDeadOrGhost, u) ~= true then
            local f = B(UnitFactionGroup, u)
            local enemy
            if type(f) == "string" and mine then enemy = f ~= mine else enemy = B(UnitIsEnemy, "player", u) == true end
            if enemy then n = n + 1 end
        end
    end
    return n
end

local function CrowdCheck()
    local limit = N.db and N.db.crowdAlert or 0
    if limit <= 0 or Quiet() then return end
    if B(UnitIsDeadOrGhost, "player") == true then return end
    local now = GetTime()
    if now - lastCrowd < 45 then return end
    local n = CountEnemies()
    if n >= limit then
        lastCrowd = now
        Banner(Spaced("OUTNUMBERED"), ("%d enemy players in view"):format(n), "")
        N.Print(("|cffff6060Outnumbered:|r %d enemy players are in view."):format(n))
    end
end

---------------------------------------------------------------------------
-- Enemy guilds
---------------------------------------------------------------------------
local guildSeen = {}
local function CheckGuild(unit)
    local db = N.db
    if not (db and db.guildAlert and next(db.guilds)) or Quiet() then return end
    if B(UnitExists, unit) ~= true or B(UnitIsPlayer, unit) ~= true then return end
    local mine = N.MyFaction()
    local f = B(UnitFactionGroup, unit)
    if f == mine then return end
    local g = B(GetGuildInfo, unit)
    if type(g) ~= "string" or g == "" or not db.guilds[g:lower()] then return end
    local full = N.UnitFull(unit)
    if not full then return end
    local key = N.Key(full)
    local now = GetTime()
    if guildSeen[key] and now - guildSeen[key] < (db.alertCooldown or 90) then return end
    guildSeen[key] = now
    local ok, _, token = pcall(UnitClass, unit)
    local c = ("|cff%s%s|r"):format(N.ClassColor(ok and not IsSecret(token) and token or nil), N.Short(full))
    Banner(Spaced("ENEMY GUILD"), c, "<" .. g .. ">")
    N.Print(("%s of <%s> is nearby."):format(c, g))
end

function X.AddTargetGuild()
    local g = B(GetGuildInfo, "target")
    if type(g) ~= "string" or g == "" then N.Print("Target an enemy player who is in a guild first.") return end
    N.db.guilds[g:lower()] = g
    N.Print(("Added <%s> to your enemy guild list."):format(g))
end

function X.ShowGuilds()
    local list = {}
    for _, g in pairs(N.db.guilds) do list[#list + 1] = "<" .. g .. ">" end
    table.sort(list)
    N.Print(#list == 0 and "Your enemy guild list is empty." or ("Enemy guilds: " .. table.concat(list, ", ")))
end

function X.ClearGuilds() N.db.guilds = {} N.Print("Enemy guild list cleared.") end

---------------------------------------------------------------------------
-- Tell your guild, announce kills, mark
---------------------------------------------------------------------------
function X.ReportTarget()
    if B(UnitExists, "target") ~= true or B(UnitIsPlayer, "target") ~= true then N.Print("Target an enemy player first.") return end
    if not (IsInGuild and IsInGuild()) then N.Print("You are not in a guild.") return end
    local full = N.UnitFull("target")
    if not full then return end
    local ok, cname = pcall(UnitClass, "target")
    local lvl = B(UnitLevel, "target")
    local zone = N.Zone()
    local msg = ("[Wrath] %s%s%s spotted%s."):format(N.Short(full),
        (ok and type(cname) == "string" and not IsSecret(cname)) and (" (" .. (lvl and (lvl .. " ") or "") .. cname .. ")") or "",
        "", zone ~= "" and (" in " .. zone) or "")
    SendChatMessage(msg, "GUILD")
end
function Wrath_ReportTarget() X.ReportTarget() end

local function Announce(kind, p, entry)
    local ch = N.db.announce
    if kind ~= "kill" or not p or not ch or ch == "OFF" then return end
    if ch == "PARTY" and not (IsInGroup and IsInGroup()) then return end
    if ch == "GUILD" and not (IsInGuild and IsInGuild()) then return end
    local text = ("[Wrath] Killed %s%s."):format(N.Short(N.FullOf(p)), (entry and entry.revenge) and " (revenge)" or "")
    pcall(SendChatMessage, text, ch)
end

local function Mark(unit)
    if not (N.db and N.db.markListed) then return end
    if B(UnitExists, unit) ~= true or B(UnitIsPlayer, unit) ~= true then return end
    local full = N.UnitFull(unit)
    local p = full and N.Get(full)
    if p and p.list then
        local cur = B(GetRaidTargetIndex, unit)
        if not cur then pcall(SetRaidTarget, unit, 8) end
    end
end

---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Enemy guild rivalry: put a guild on the enemy list after its players have killed you enough times
---------------------------------------------------------------------------
N.DEFAULTS.autoAddGuild = 0        -- add a guild to the enemy list after this many deaths to its players (0 = never)

local function GuildRivalry(kind, p)
    local limit = N.db and N.db.autoAddGuild or 0
    if kind ~= "death" or limit <= 0 or not p or not p.guild then return end
    local s = N.Store()
    local n = s and s.byGuildD and s.byGuildD[p.guild] or 0
    if n >= limit and not N.db.guilds[p.guild:lower()] then
        N.db.guilds[p.guild:lower()] = p.guild
        N.Print(("<%s> has killed you %d times and is now on your enemy guild list."):format(p.guild, n))
    end
end

---------------------------------------------------------------------------
-- Sharing the hit list with guildmates running Wrath. Received names wait until you accept them.
---------------------------------------------------------------------------
local SHARE = "WRATHL"
local incoming = {}
pcall(function() if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(SHARE) end end)

function X.ShareList()
    if not (IsInGuild and IsInGuild()) then N.Print("You are not in a guild.") return end
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then N.Print("Sharing is not available here.") return end
    local s = N.Store()
    if not s then return end
    local n = 0
    for _, p in pairs(s.players) do
        if p.list then
            local line = table.concat({ "P", N.FullOf(p), p.prio or 2, p.class or "", p.guild or "" }, "|")
            if #line < 240 then
                pcall(C_ChatInfo.SendAddonMessage, SHARE, line, "GUILD")
                n = n + 1
            end
        end
    end
    N.Print(n == 0 and "Your hit list is empty, nothing to share." or ("Shared %d players with your guild."):format(n))
end

function X.AcceptShared()
    local n = 0
    for key, e in pairs(incoming) do
        local p, new = N.ListAdd(e.full, { class = e.class, guild = e.guild })
        if p then
            if new then p.prio = e.prio n = n + 1 end
        end
        incoming[key] = nil
    end
    N.Print(n == 0 and "No shared players waiting." or ("Added %d shared players to your hit list."):format(n))
end

N.On("CHAT_MSG_ADDON", function(_, prefix, text, channel, sender)
    if prefix ~= SHARE or channel ~= "GUILD" or type(text) ~= "string" or IsSecret(text) then return end
    local me = (N.MyName and N.MyName()) or UnitName("player")
    if type(sender) == "string" and sender:match("^[^%-]+") == me then return end
    local tag, full, prio, class, guild = strsplit("|", text)
    if tag ~= "P" or not full or full == "" or #full > 60 then return end
    local key = N.Key(full)
    if incoming[key] then return end
    local p = N.Get(full)
    if p and p.list then return end
    local count = 0
    for _ in pairs(incoming) do count = count + 1 end
    if count >= 200 then return end
    incoming[key] = { full = full, prio = tonumber(prio) or 2, class = class ~= "" and class or nil, guild = guild ~= "" and guild or nil }
    X.sharedNote = X.sharedNote or GetTime()
    if C_Timer and C_Timer.After then
        C_Timer.After(3, function()
            if X.sharedNote and GetTime() - X.sharedNote >= 2.9 then
                X.sharedNote = nil
                local c = 0 for _ in pairs(incoming) do c = c + 1 end
                if c > 0 then N.Print(("A guildmate shared %d players. Alt-click the minimap button, More alerts and tools, Add shared players, to add them."):format(c)) end
            end
        end)
    end
end)

---------------------------------------------------------------------------
-- Looking at a guildmate's hit list without importing it. Guildmates running Wrath answer a request with their list
-- (if they allow it) and you read it in a window. Nothing is added to your own list.
---------------------------------------------------------------------------
N.DEFAULTS.shareView = true        -- let guildmates who run Wrath look at my hit list and totals
local remote, remoteOrder = {}, {}
local lastAnswer = {}
local viewFrame, viewSel

local function Whisper(to, msg) pcall(C_ChatInfo.SendAddonMessage, SHARE, msg, "WHISPER", to) end

local function AnswerView(to)
    if not (N.db and N.db.shareView) then Whisper(to, "N") return end
    local now = GetTime()
    if lastAnswer[to] and now - lastAnswer[to] < 20 then return end
    lastAnswer[to] = now
    local s = N.Store()
    if not s then return end
    local t = s.totals
    Whisper(to, table.concat({ "S", t.kills or 0, t.deaths or 0, t.best or 0 }, "|"))
    local n = 0
    for _, p in pairs(s.players) do
        if p.list and n < 150 then
            local line = table.concat({ "L", N.FullOf(p), p.prio or 2, p.class or "", p.guild or "", p.k or 0, N.Deaths(p), p.zone or "" }, "|")
            if #line < 240 then Whisper(to, line) n = n + 1 end
        end
    end
    Whisper(to, "E")
end

local function ViewText()
    local r = viewSel and remote[viewSel]
    if not r then return "Press Refresh. Guildmates who run Wrath and share their list will appear above." end
    local out = { ("|cffffd140%s|r   %d kills, %d deaths, best streak %d"):format(N.Short(viewSel), r.kills, r.deaths, r.best), "" }
    table.sort(r.list, function(a, b) if a.prio ~= b.prio then return a.prio < b.prio end return a.full < b.full end)
    for _, e in ipairs(r.list) do
        local pr = N.PRIO[e.prio] or N.PRIO[2]
        out[#out + 1] = ("|cff%s%s|r  |cff%s%s|r%s  |cff40ff40%d|r : |cffff5050%d|r  |cff8a8f98%s|r"):format(
            pr[2], "\226\128\162", N.ClassColor(e.class), N.Short(e.full), e.guild and ("  |cff99e699<" .. e.guild .. ">|r") or "", e.k, e.d, e.zone or "")
    end
    if #r.list == 0 then out[#out + 1] = "Their hit list is empty." end
    return table.concat(out, "\n")
end

local function ViewRefresh()
    if not viewFrame then return end
    for i, b in ipairs(viewFrame.pick) do
        local name = remoteOrder[i]
        if name then b:SetText(N.Short(name)) b:Show() b:SetEnabled(name ~= viewSel) else b:Hide() end
    end
    viewFrame.text:SetText(ViewText())
    viewFrame.text:SetHeight(math.max(300, viewFrame.text:GetStringHeight() + 10))
end

local function BuildView()
    if viewFrame then return end
    viewFrame = N.WinLook.NewWindow("WrathGuildFrame")
    N.WinLook.Attach("guildlists", viewFrame)
    local f = viewFrame
    f:SetFrameStrata("DIALOG") f:SetToplevel(true) f:SetSize(520, 440) f:SetPoint("CENTER", -200, 0)
    f:SetMovable(true) f:EnableMouse(true) f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving) f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    if f.TitleText then f.TitleText:SetText("|cffd9534fWrath|r  guild hit lists") end
    if UISpecialFrames then table.insert(UISpecialFrames, "WrathGuildFrame") end
    local rf = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    rf:SetSize(80, 22) rf:SetPoint("TOPLEFT", 14, -30) rf:SetText("Refresh")
    rf:SetScript("OnClick", function() X.RequestView() end)
    f.pick = {}
    local prev = rf
    for i = 1, 5 do
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(80, 22) b:SetPoint("LEFT", prev, "RIGHT", 4, 0)
        b:SetScript("OnClick", function() viewSel = remoteOrder[i] ViewRefresh() end)
        b:Hide()
        f.pick[i] = b prev = b
    end
    local sc = CreateFrame("ScrollFrame", "WrathGuildScroll", f, "UIPanelScrollFrameTemplate")
    sc:SetPoint("TOPLEFT", 14, -62) sc:SetPoint("BOTTOMRIGHT", -34, 14)
    f.text = sc:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    local holder = CreateFrame("Frame", nil, sc)
    holder:SetSize(460, 300)
    sc:SetScrollChild(holder)
    f.text:SetParent(holder)
    f.text:SetPoint("TOPLEFT", 0, 0) f.text:SetWidth(460) f.text:SetJustifyH("LEFT") f.text:SetJustifyV("TOP")
    f:Hide()
end

function X.RequestView()
    if not (IsInGuild and IsInGuild()) then N.Print("You are not in a guild.") return end
    remote, remoteOrder, viewSel = {}, {}, nil
    pcall(C_ChatInfo.SendAddonMessage, SHARE, "Q", "GUILD")
    ViewRefresh()
end

function X.OpenView()
    BuildView()
    if viewFrame:IsShown() then viewFrame:Hide() return end
    viewFrame:Show()
    X.RequestView()
end

N.On("CHAT_MSG_ADDON", function(_, prefix, text, channel, sender)
    if prefix ~= SHARE or type(text) ~= "string" or IsSecret(text) or type(sender) ~= "string" then return end
    local me = UnitName("player")
    if sender:match("^[^%-]+") == me then return end
    if channel == "GUILD" and text == "Q" then
        AnswerView(sender)
    elseif channel == "WHISPER" then
        local tag, a, b, c, d, e, f2, g = strsplit("|", text)
        local r = remote[sender]
        if tag == "S" then
            if not r then r = { kills = 0, deaths = 0, best = 0, list = {} } remote[sender] = r remoteOrder[#remoteOrder + 1] = sender end
            r.kills, r.deaths, r.best = tonumber(a) or 0, tonumber(b) or 0, tonumber(c) or 0
            if not viewSel then viewSel = sender end
        elseif tag == "L" and r and #r.list < 150 and a and #a <= 60 then
            r.list[#r.list + 1] = { full = a, prio = tonumber(b) or 2, class = c ~= "" and c or nil, guild = d ~= "" and d or nil,
                k = tonumber(e) or 0, d = tonumber(f2) or 0, zone = g }
        elseif tag == "E" or tag == "N" then
            -- done
        end
        if tag == "S" or tag == "L" or tag == "E" then ViewRefresh() end
    end
end)

N.AddHook("loaded", function()
    N.AddHook("recorded", GuildRivalry)
    WrapDamage()
    WrapDeath()
    N.AddHook("recorded", Announce)
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(2, CrowdCheck) end
end)
N.On("NAME_PLATE_UNIT_ADDED", function(_, unit) if type(unit) == "string" and not IsSecret(unit) then CheckGuild(unit) end end)
N.On("PLAYER_TARGET_CHANGED", function() CheckGuild("target") Mark("target") end)
N.On("UPDATE_MOUSEOVER_UNIT", function() CheckGuild("mouseover") end)
