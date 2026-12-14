-- Alert.lua: warns you when a player on your hit list comes into view, and says so when you settle a score.
local ADDON_NAME, N = ...
local A = {}
N.Alert = A

local last = {}        -- key -> GetTime() of the last alert for that player

---------------------------------------------------------------------------
-- Banner
---------------------------------------------------------------------------
local banner
local function Build()
    if banner then return end
    banner = CreateFrame("Frame", "WrathBanner", UIParent, "BackdropTemplate")
    banner:SetSize(420, 78)
    banner:SetFrameStrata("FULLSCREEN_DIALOG")
    banner:SetClampedToScreen(true)
    banner:SetMovable(true)
    banner:EnableMouse(true)
    banner:RegisterForDrag("LeftButton")
    local pos = N.db.bannerPos
    if pos and pos.point then banner:SetPoint(pos.point, UIParent, pos.rel or pos.point, pos.x or 0, pos.y or 0) else banner:SetPoint("TOP", UIParent, "TOP", 0, -150) end
    banner:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
    banner:SetBackdropColor(0.07, 0.03, 0.03, 0.92)
    banner:SetBackdropBorderColor(0.85, 0.33, 0.31, 1)
    banner.top = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    banner.top:SetPoint("TOP", 0, -8)
    banner.name = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    banner.name:SetPoint("TOP", banner.top, "BOTTOM", 0, -4)
    banner.sub = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    banner.sub:SetPoint("BOTTOM", 0, 9)
    banner:SetScript("OnDragStart", function(self) if not N.db.bannerLock then self:StartMoving() end end)
    banner:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint(1)
        N.db.bannerPos = { point = point, rel = rel, x = x, y = y }
    end)
    banner:SetScript("OnMouseUp", function(self, b) if b == "RightButton" then self:Hide() end end)
    banner:SetScript("OnUpdate", function(self, dt)
        self.age = (self.age or 0) + dt
        local life = N.db.bannerSeconds or 5
        if self.age > life then self:Hide() return end
        local a = 1
        if self.age < 0.25 then a = self.age / 0.25 elseif self.age > life - 1 then a = life - self.age end
        self:SetAlpha(math.max(0, math.min(1, a)))
    end)
    banner:Hide()
end

local function ShowBanner(top, nameText, sub)
    Build()
    banner.top:SetText(top)
    banner.name:SetText(nameText)
    banner.sub:SetText(sub or "")
    banner.age = 0
    banner:SetAlpha(0)
    banner:Show()
end

local function Play()
    local id = (_G.SOUNDKIT and _G.SOUNDKIT.RAID_WARNING) or 8959
    pcall(PlaySound, id, "Master")
end

local function Colored(p, full)
    local nm = N.Short(full or N.FullOf(p))
    return ("|cff%s%s|r"):format(N.ClassColor(p.class), nm)
end

local function Describe(p)
    local bits = {}
    if p.level and p.level > 0 then bits[#bits + 1] = "level " .. p.level elseif p.level == -1 then bits[#bits + 1] = "level ??" end
    if p.class then bits[#bits + 1] = N.ClassName(p.class) end
    if p.guild then bits[#bits + 1] = "<" .. p.guild .. ">" end
    local line = table.concat(bits, " ")
    local score = ("you %d - %d them"):format(p.k or 0, N.Deaths(p))
    if line ~= "" then line = line .. "  -  " end
    return line .. score
end

---------------------------------------------------------------------------
-- A hit-list player is in view
---------------------------------------------------------------------------
A.Banner, A.Play = ShowBanner, Play

function A.Spot(p, full, force)
    local db = N.db
    if not (db and db.alerts) or not p then return end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return end
    if not force and N.InPvPInstance() and not db.alertInPvP then return end
    local key = N.Key(full)
    local now = GetTime()
    if not force and last[key] and now - last[key] < (db.alertCooldown or 90) then return end
    last[key] = now

    local nem = N.Nemesis()
    local isNem = nem and nem == p and N.Deaths(p) >= 2
    local prio = N.PRIO[p.prio or 2] or N.PRIO[2]
    local top = isNem and "A R C H N E M E S I S" or "H I T   L I S T"
    if db.alertBanner then ShowBanner("|cffd9534f" .. top .. "|r", Colored(p, full), Describe(p) .. (p.note and ("  -  " .. p.note) or "")) end
    if db.alertSound and (not db.soundHighOnly or p.prio == 1) then Play() end
    if db.alertChat then
        N.Print(("%s%s is nearby%s%s."):format(isNem and "Your archnemesis " or "", Colored(p, full),
            (p.prio == 1) and " (high priority)" or "", (N.Zone() ~= "") and (" in " .. N.Zone()) or ""))
    end
    N.Fire("alerted", p)
end

function A.Test()
    local p = { name = "Testplayer", class = "ROGUE", level = 60, guild = "Test Guild", k = 2, d = 3, dg = 0, prio = 1, note = "Test alert" }
    local db = N.db
    ShowBanner("|cffd9534fH I T   L I S T|r", Colored(p, "Testplayer"), Describe(p) .. "  -  Test alert")
    if db.alertSound then Play() end
end

-- say so when you kill someone who has killed you before
N.AddHook("loaded", function()
    N.AddHook("recorded", function(kind, p, entry)
        if kind ~= "kill" or not (N.db.revengeMsg and entry and entry.revenge) then return end
        N.Print(("Revenge: you killed %s, who has killed you %d time%s."):format(Colored(p), N.Deaths(p), N.Deaths(p) == 1 and "" or "s"))
        if N.db.alertBanner and p.list then ShowBanner("|cffd9534fR E V E N G E|r", Colored(p), Describe(p)) end
    end)
end)
