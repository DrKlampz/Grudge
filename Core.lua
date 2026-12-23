-- Wrath: a hit list for enemy-faction players, with kill and death records.
-- Core.lua holds settings, shared helpers, name handling, events and the slash command.
local ADDON_NAME, N = ...
N.name = ADDON_NAME

local function IsSecret(v) return issecretvalue ~= nil and issecretvalue(v) end
N.IsSecret = IsSecret
local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
N.Trim = Trim

-- Settings are shared by every character on the account. The records (who is on the hit list, kills, deaths) are not:
-- each character keeps its own under WrathDB.chars[<name>-<realm>].
N.DEFAULTS = {
    minimap = { show = true, angle = 200 },
    alerts = true,            -- warn when a hit-list player comes into view
    alertBanner = true,
    alertSound = true,
    alertChat = true,
    alertCooldown = 90,       -- seconds before the same player can warn again
    alertInPvP = false,       -- also warn inside battlegrounds and arenas (they are full of enemies)
    soundHighOnly = false,    -- only play the sound for High priority players
    bannerSeconds = 5,
    bannerPos = {},
    bannerLock = false,
    trackKills = true,
    trackDeaths = true,
    countLikely = true,       -- count deaths where the game did not say who did it but one enemy was clearly on you
    autoAddDeaths = 2,        -- put a player on the hit list after this many deaths to them (0 = never)
    revengeMsg = true,        -- say so when you kill someone who killed you before
    tooltip = true,           -- add a hit-list line to the tooltip of players you point at
    keepLog = 100,
    debug = false,
}

local function Merge(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            if k ~= "bannerPos" then Merge(dst[k], v) end
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

function N.Print(msg) print("|cffd9534fWrath:|r " .. tostring(msg)) end
local Print = N.Print

function N.Debug(msg)
    if not (N.db and N.db.debug) then return end
    print("|cff888888Wrath debug:|r " .. tostring(msg))
end

local reported = {}
function N.ReportError(what, err)
    if N.Issue then N.Issue("lua", what, err) end
    if reported[what] then return end
    reported[what] = true
    Print(("|cffff5555Something went wrong in %s:|r %s"):format(what, tostring(err)))
end

-- a routine happening that is not a problem: filed under Notes in the issue window
function N.Note(what, msg)
    if N.Issue then N.Issue("note", what, msg) end
end

local hooks, handlers = {}, {}
function N.AddHook(name, fn) hooks[name] = hooks[name] or {}; table.insert(hooks[name], fn) end
function N.Fire(name, ...)
    for _, fn in ipairs(hooks[name] or {}) do
        local ok, err = pcall(fn, ...)
        if not ok then N.ReportError("Wrath (" .. name .. ")", err) end
    end
end
local frame = CreateFrame("Frame")
function N.On(event, fn)
    handlers[event] = handlers[event] or {}
    table.insert(handlers[event], fn)
    pcall(frame.RegisterEvent, frame, event)
end
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if (...) ~= ADDON_NAME then return end
        WrathDB = WrathDB or {}
        N.db = Merge(WrathDB, N.DEFAULTS)
        WrathDB.chars = WrathDB.chars or {}
        N.Fire("loaded")
        return
    end
    for _, fn in ipairs(handlers[event] or {}) do
        local ok, err = pcall(fn, event, ...)
        if not ok then N.ReportError("Wrath (" .. event .. ")", err) end
    end
end)
frame:RegisterEvent("ADDON_LOADED")

---------------------------------------------------------------------------
-- Names. Every player is kept as Name-Realm, so two players with one name on different realms stay apart.
---------------------------------------------------------------------------
-- The realm name exactly as the game gives it (CAMWOW US1 Realm 8 PvP), or nil while the game reports nothing yet,
-- which it does early after login. Never guessed.
-- This client sometimes reports no realm name (right after login, and on some characters for a long time). Then the
-- other name call and the last realm seen on this account are used, so the records are never lost for want of a realm.
function N.MyRealm()
    for _, fn in ipairs({ GetRealmName, GetNormalizedRealmName }) do
        if fn then
            local ok, r = pcall(fn)
            if ok and type(r) == "string" and not IsSecret(r) and r ~= "" then
                if _G.WrathDB then _G.WrathDB.lastRealm = r end
                return r
            end
        end
    end
    local last = _G.WrathDB and _G.WrathDB.lastRealm
    if type(last) == "string" and last ~= "" then return last end
    return nil
end

local function Squash(r) return (tostring(r or ""):gsub("[%s%-']", ""):lower()) end
N.Squash = Squash

-- This client has two-part character names (Dr Flamel). UnitName and GetPlayerInfoByGUID may hand back the second
-- part as their second value, which is not a realm. Returns name, realm (realm nil when there is none).
function N.JoinName(first, second)
    if type(first) ~= "string" or IsSecret(first) or first == "" then return nil end
    if type(second) ~= "string" or IsSecret(second) or second == "" then return first, nil end
    local mine = N.MyRealm()
    local isRealm = (mine and Squash(second) == Squash(mine)) or second:find("^CAMWOW") ~= nil
    if isRealm then return first, second end
    if first:find(" ", 1, true) then return first, nil end
    return first .. " " .. second, nil
end

-- "Name", "Name-Realm" or (name, realm) -> "Name-Realm". Case is kept as given; keys are lower case.
function N.Full(name, realm)
    if type(name) ~= "string" or IsSecret(name) then return nil end
    name = Trim(name)
    if name == "" then return nil end
    if not realm then
        local n, r = name:match("^([^%-]+)%-(.+)$")
        if n then name, realm = n, r end
    end
    if type(realm) ~= "string" or IsSecret(realm) or realm == "" then realm = N.MyRealm() end
    if realm and realm ~= "" then return name .. "-" .. realm end
    return name
end

-- typed by hand: every word gets a capital first letter, as character names have
function N.Typed(text)
    text = Trim(text)
    local n, r = text:match("^([^%-]+)%-(.+)$")
    local nm = n or text
    nm = nm:gsub("(%S)(%S*)", function(a, b) if a:byte() < 128 then return a:upper() .. b:lower() end return a .. b end)
    return N.Full(nm, r)
end

function N.Key(full) return full and full:lower() or nil end

-- "Name" when the player is on your realm, "Name-Realm" otherwise
function N.Short(full)
    if not full then return "?" end
    local n, r = full:match("^([^%-]+)%-(.+)$")
    if not n then return full end
    local mine = N.MyRealm()
    if mine and Squash(r) == Squash(mine) then return n end
    return full
end

function N.UnitFull(unit)
    if not unit then return nil end
    local ok, n, r = pcall(UnitName, unit)
    if not ok or type(n) ~= "string" or IsSecret(n) or n == "" then return nil end
    if _G.UNKNOWNOBJECT and n == _G.UNKNOWNOBJECT then return nil end
    local name, realm = N.JoinName(n, r)
    return N.Full(name, realm)
end

local function Plain(v, kind)
    if v == nil or IsSecret(v) then return nil end
    if kind and type(v) ~= kind then return nil end
    return v
end
N.Plain = Plain

function N.Ago(t)
    if not t or t == 0 then return "never" end
    local s = math.max(0, time() - t)
    if s < 90 then return "just now" end
    if s < 3600 then return math.floor(s / 60) .. "m ago" end
    if s < 86400 then return math.floor(s / 3600) .. "h ago" end
    return math.floor(s / 86400) .. "d ago"
end

local CLASS_FALLBACK = {
    WARRIOR = "c79c6e", PALADIN = "f58cba", HUNTER = "abd473", ROGUE = "fff569", PRIEST = "ffffff",
    SHAMAN = "0070de", MAGE = "69ccf0", WARLOCK = "9482c9", DRUID = "ff7d0a", DEATHKNIGHT = "c41f3b",
}
function N.ClassColor(token)
    local c = _G.RAID_CLASS_COLORS and token and _G.RAID_CLASS_COLORS[token]
    if c then return ("%02x%02x%02x"):format(math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5), math.floor(c.b * 255 + 0.5)) end
    return CLASS_FALLBACK[token or ""] or "cccccc"
end

function N.ClassName(token)
    if not token then return "" end
    local loc = _G.LOCALIZED_CLASS_NAMES_MALE
    return (loc and loc[token]) or (token:sub(1, 1) .. token:sub(2):lower())
end

function N.Zone()
    local z = (GetRealZoneText and GetRealZoneText()) or (GetZoneText and GetZoneText()) or ""
    if type(z) ~= "string" or IsSecret(z) then return "" end
    return z
end

function N.InPvPInstance()
    local ok, inInst, t = pcall(IsInInstance)
    return ok and inInst and (t == "pvp" or t == "arena") or false
end

function N.MyFaction()
    local ok, f = pcall(UnitFactionGroup, "player")
    if ok and type(f) == "string" and not IsSecret(f) then return f end
end

SLASH_WRATH1 = "/wrath"
SLASH_WRATH2 = "/bh"
SlashCmdList.WRATH = function(input)
    local cmd, rest = Trim(input):match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    if cmd == "debug" then
        local v = rest:lower()
        if v == "on" then N.db.debug = true elseif v == "off" then N.db.debug = false else N.db.debug = not N.db.debug end
        Print("Debug " .. (N.db.debug and "on." or "off."))
    elseif cmd == "bounty" then
        if N.Bounty then N.Bounty.Toggle() end
    elseif cmd == "guild" then
        if N.Extra then N.Extra.OpenView() end
    elseif cmd == "sources" then
        if N.Track then N.Track.Report() end
    else
        if N.UI then N.UI.Toggle() end
    end
end

-- key binding names (Bindings.xml)
BINDING_HEADER_WRATH = "Wrath"
BINDING_NAME_WRATH_ADD = "Add target to hit list"
BINDING_NAME_WRATH_TOGGLE = "Show or hide the window"
BINDING_NAME_WRATH_REPORT = "Tell my guild where my target is"
