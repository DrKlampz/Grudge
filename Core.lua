-- Bountyhound: a hit list for enemy-faction players, with kill and death records.
-- Core.lua holds settings, shared helpers, name handling, events and the slash command.
local ADDON_NAME, N = ...
N.name = ADDON_NAME

local function IsSecret(v) return issecretvalue ~= nil and issecretvalue(v) end
N.IsSecret = IsSecret
local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
N.Trim = Trim

-- Settings are shared by every character on the account. The records (who is on the hit list, kills, deaths) are not:
-- each character keeps its own under BountyhoundDB.chars[<name>-<realm>].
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

function N.Print(msg) print("|cffd9534fBountyhound:|r " .. tostring(msg)) end
local Print = N.Print

function N.Debug(msg)
    if not (N.db and N.db.debug) then return end
    print("|cff888888Bountyhound debug:|r " .. tostring(msg))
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
        if not ok then N.ReportError("Bountyhound (" .. name .. ")", err) end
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
        BountyhoundDB = BountyhoundDB or {}
        N.db = Merge(BountyhoundDB, N.DEFAULTS)
        BountyhoundDB.chars = BountyhoundDB.chars or {}
        N.Fire("loaded")
        return
    end
    for _, fn in ipairs(handlers[event] or {}) do
        local ok, err = pcall(fn, event, ...)
        if not ok then N.ReportError("Bountyhound (" .. event .. ")", err) end
    end
end)
frame:RegisterEvent("ADDON_LOADED")

---------------------------------------------------------------------------
-- Names. Every player is kept as Name-Realm, so two players with one name on different realms stay apart.
---------------------------------------------------------------------------
local myRealm
function N.MyRealm()
    if myRealm then return myRealm end
    local r = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or nil
    if type(r) ~= "string" or IsSecret(r) or r == "" then return nil end
    r = r:gsub("[%s%-]", "")
    myRealm = r
    return r
end

local function CleanRealm(r)
    r = tostring(r or ""):gsub("[%s%-]", "")
    return r
end

-- "Name", "Name-Realm" or (name, realm) -> "Name-Realm"
function N.Full(name, realm)
    if type(name) ~= "string" or IsSecret(name) then return nil end
    name = Trim(name)
    if name == "" then return nil end
    if not realm then
        local n, r = name:match("^([^%-]+)%-(.+)$")
        if n then name, realm = n, r end
    end
    realm = (type(realm) == "string" and not IsSecret(realm) and realm ~= "") and CleanRealm(realm) or N.MyRealm()
    -- capitalise a typed name: first letter up, the rest down (the game does the same)
    local first = name:sub(1, 1)
    if first:byte() and first:byte() < 128 then
        name = first:upper() .. name:sub(2):lower()
    end
    if realm and realm ~= "" then return name .. "-" .. realm end
    return name
end

function N.Key(full) return full and full:lower() or nil end

-- "Name" when the player is on your realm, "Name-Realm" otherwise
function N.Short(full)
    if not full then return "?" end
    local n, r = full:match("^([^%-]+)%-(.+)$")
    if not n then return full end
    if r == N.MyRealm() then return n end
    return full
end

function N.UnitFull(unit)
    if not unit then return nil end
    local ok, n, r = pcall(UnitName, unit)
    if not ok or type(n) ~= "string" or IsSecret(n) or n == "" then return nil end
    if _G.UNKNOWNOBJECT and n == _G.UNKNOWNOBJECT then return nil end
    if IsSecret(r) then r = nil end
    return N.Full(n, r)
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

SLASH_BOUNTYHOUND1 = "/bountyhound"
SLASH_BOUNTYHOUND2 = "/bh"
SlashCmdList.BOUNTYHOUND = function(input)
    local cmd, rest = Trim(input):match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    if cmd == "debug" then
        local v = rest:lower()
        if v == "on" then N.db.debug = true elseif v == "off" then N.db.debug = false else N.db.debug = not N.db.debug end
        Print("Debug " .. (N.db.debug and "on." or "off."))
    elseif cmd == "sources" then
        if N.Track then N.Track.Report() end
    else
        if N.UI then N.UI.Toggle() end
    end
end

-- key binding names (Bindings.xml)
BINDING_HEADER_BOUNTYHOUND = "Bountyhound"
BINDING_NAME_BOUNTYHOUND_ADD = "Add target to hit list"
BINDING_NAME_BOUNTYHOUND_TOGGLE = "Show or hide the window"
