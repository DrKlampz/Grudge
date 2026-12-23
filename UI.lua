-- Wrath window: Hit list, Nemesis (who kills you most), Prey (who you kill most) and Log. Plain frames, no libraries.
local ADDON_NAME, N = ...
local UI = {}
N.UI = UI

local frame
local tab = "list"
local sel                -- key of the selected player
local ROWS = 11
local ROW_H = 24
local TABS = { { "list", "Hit list" }, { "nemesis", "Nemesis" }, { "prey", "Prey" }, { "log", "Log" }, { "stats", "Stats" } }

local function Button(parent, text, w, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local data = {}
local function Rows()
    wipe(data)
    local s = N.Store()
    if not s then return data end
    if tab == "list" then
        for _, p in pairs(s.players) do if p.list then data[#data + 1] = p end end
        table.sort(data, function(a, b)
            if (a.prio or 2) ~= (b.prio or 2) then return (a.prio or 2) < (b.prio or 2) end
            local x, y = N.Deaths(a), N.Deaths(b)
            if x ~= y then return x > y end
            return (a.name or "") < (b.name or "")
        end)
    elseif tab == "nemesis" then
        for _, p in ipairs(N.Ranked(N.Deaths)) do data[#data + 1] = p end
    elseif tab == "prey" then
        for _, p in ipairs(N.Ranked(function(p) return p.k or 0 end)) do data[#data + 1] = p end
    elseif tab == "stats" then
        for _, e in ipairs(N.StatsLines()) do data[#data + 1] = e end
    else
        for _, e in ipairs(s.log) do data[#data + 1] = e end
    end
    return data
end

local function Selected()
    return sel and N.Get(sel) or nil
end

local function Count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

local function Head()
    local s = N.Store()
    if not s then return "", "" end
    local t = s.totals
    if tab == "list" then
        local n = 0
        for _, p in pairs(s.players) do if p.list then n = n + 1 end end
        return ("%d on your hit list.   Kills %d, deaths %d, best streak %d."):format(n, t.kills, t.deaths, t.best),
            "Click a player to select. Right-click a player to remove them. Hover for details."
    elseif tab == "nemesis" then
        local nem = N.Nemesis()
        if nem then
            return ("Archnemesis: |cff%s%s|r  -  has killed you %d time%s."):format(N.ClassColor(nem.class), N.Short(N.FullOf(nem)), N.Deaths(nem), N.Deaths(nem) == 1 and "" or "s"),
                "Everyone who has killed you, most deaths first. Click to select, then add them to the hit list."
        end
        return "No archnemesis yet.", "When an enemy player kills you, they are recorded here."
    elseif tab == "prey" then
        local prey = N.Prey()
        if prey then
            return ("Favourite prey: |cff%s%s|r  -  you have killed them %d time%s."):format(N.ClassColor(prey.class), N.Short(N.FullOf(prey)), prey.k, prey.k == 1 and "" or "s"),
                ("Total kills %d (%d killing blows). Current streak %d, best %d. Revenge kills %d."):format(t.kills, t.kb, t.streak, t.best, t.rev)
        end
        return "No kills recorded yet.", "Kills you take part in are recorded here."
    end
    if tab == "stats" then
        return ("%s kills, %s deaths, kill/death %s."):format(N.Num(t.kills), N.Num(t.deaths), t.deaths == 0 and (t.kills .. " : 0") or ("%.2f"):format(t.kills / t.deaths)),
            "Hover a line for the top of its list. Damage and healing come from your combat chat lines."
    end
    return ("%d events kept."):format(#s.log), "Newest first."
end

local function Fill()
    if not (frame and frame:IsShown() and N.db) then return end
    local rows = Rows()
    local h, sub = Head()
    frame.head:SetText(h)
    frame.sub:SetText(sub)
    local offset = FauxScrollFrame_GetOffset(frame.scroll)
    FauxScrollFrame_Update(frame.scroll, #rows, ROWS, ROW_H)
    frame.empty:SetShown(#rows == 0)
    frame.empty:SetText(tab == "stats" and "No records yet." or tab == "list" and "Nobody yet. Target an enemy player and press Add target, or type a name below."
        or tab == "log" and "Nothing yet. Kills and deaths against enemy players show up here."
        or "Nothing yet.")
    for i = 1, ROWS do
        local r, e = frame.rows[i], rows[i + offset]
        if e then
            r:Show()
            r.entry = e
            r.val:SetText("")
            if tab == "stats" then
                r.dot:Hide() r.info:SetText("") r.score:SetText("") r.ago:SetText("") r.hl:Hide()
                if e.head then
                    r.name:SetText("|cffd9534f" .. e.head .. "|r")
                else
                    r.name:SetText("|cffc8c8c8" .. e.label .. "|r")
                    r.val:SetText(e.value or "")
                end
            elseif tab == "log" then
                r.dot:Hide()
                local who = N.Short(e.who)
                if e.kind == "kill" then
                    r.name:SetText(("|cff40ff40Killed|r %s%s"):format(who, e.revenge and "  |cffffd140revenge|r" or ""))
                else
                    r.name:SetText(("|cffff5050Killed by|r %s%s%s"):format(who, e.sure and "" or "  |cff9aa0a8likely|r", e.ganked and "  |cffff9060ganked|r" or ""))
                end
                r.info:SetText(e.zone or "")
                r.score:SetText("")
                r.ago:SetText(N.Ago(e.t))
                r.hl:Hide()
            else
                local key = N.Key(N.FullOf(e))
                local pr = N.PRIO[e.prio or 2] or N.PRIO[2]
                r.dot:Show()
                r.dot:SetVertexColor(tonumber(pr[2]:sub(1, 2), 16) / 255, tonumber(pr[2]:sub(3, 4), 16) / 255, tonumber(pr[2]:sub(5, 6), 16) / 255)
                r.dot:SetShown(e.list and true or false)
                r.name:SetText(("|cff%s%s|r"):format(N.ClassColor(e.class), N.Short(N.FullOf(e))))
                local bits = {}
                if e.level and e.level > 0 then bits[#bits + 1] = e.level elseif e.level == -1 then bits[#bits + 1] = "??" end
                if e.class then bits[#bits + 1] = N.ClassName(e.class) end
                if e.guild then bits[#bits + 1] = "|cff99e699<" .. e.guild .. ">|r" end
                if e.zone and e.zone ~= "" then bits[#bits + 1] = "|cff8a8f98" .. e.zone .. "|r" end
                r.info:SetText(table.concat(bits, " "))
                r.score:SetText(("|cff40ff40%d|r : |cffff5050%d|r"):format(e.k or 0, N.Deaths(e)))
                r.ago:SetText(N.Ago(e.last))
                r.hl:SetShown(sel == key)
            end
        else
            r:Hide()
            r.entry = nil
        end
    end
    -- the controls under the list
    local p = Selected()
    local listTab = tab ~= "log" and tab ~= "stats"
    frame.note:SetShown(listTab)
    frame.noteLabel:SetShown(listTab)
    frame.prio:SetShown(listTab and p ~= nil and p.list == true)
    frame.toggle:SetShown(listTab and p ~= nil)
    frame.bounty:SetShown(listTab and p ~= nil)
    if p then
        frame.toggle:SetText(p.list and "Remove" or "Add to list")
        local pr = N.PRIO[p.prio or 2]
        frame.prio:SetText(pr[1])
        if not frame.note:HasFocus() and frame.noteFor ~= sel then
            frame.note:SetText(p.note or "")
            frame.noteFor = sel
        end
    else
        frame.noteFor = nil
        if not frame.note:HasFocus() then frame.note:SetText("") end
    end
    for _, t in ipairs(frame.tabs) do t.btn:SetEnabled(t.id ~= tab) end
end

local function SaveNote()
    local p = Selected()
    if p and frame.noteFor == sel then N.SetNote(N.FullOf(p), frame.note:GetText()) end
end

local function AddName(text)
    text = N.Trim(text)
    if text == "" then return end
    local full = N.Typed(text)
    if not full then return end
    local p, isNew = N.ListAdd(full, N.Track and N.Track.InfoByName and N.Track.InfoByName(full) or nil)
    if p then
        sel = N.Key(full)
        N.Print(isNew and ("%s added to your hit list."):format(N.Short(full)) or ("%s is already on your hit list."):format(N.Short(full)))
    end
end

function UI.AddTarget()
    if not UnitExists("target") then N.Print("Target an enemy player first.") return end
    if not UnitIsPlayer("target") then N.Print("That is not a player.") return end
    local full = N.UnitFull("target")
    if not full then N.Print("The game is not showing that player's name right now.") return end
    local mine, theirs = N.MyFaction(), UnitFactionGroup("target")
    if mine and theirs and mine == theirs then N.Print(N.Short(full) .. " is on your own faction.") return end
    local info = N.Track and N.Track.Info and N.Track.Info("target") or nil
    local p, isNew = N.ListAdd(full, info)
    if p then
        sel = N.Key(full)
        N.Print(isNew and ("%s added to your hit list."):format(N.Short(full)) or ("%s is already on your hit list."):format(N.Short(full)))
    end
end
function Wrath_AddTarget() UI.AddTarget() end

local function Build()
    if frame then return end
    frame = N.WinLook.NewWindow("WrathFrame")
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetSize(560, 500)
    if N.WinLook then N.WinLook.Attach("main", frame) end
    frame:SetPoint("CENTER", 200, 0)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetClampedToScreen(true)
    if frame.TitleText then frame.TitleText:SetText("|cffd9534fWrath|r") end
    if UISpecialFrames then table.insert(UISpecialFrames, "WrathFrame") end

    frame.tabs = {}
    local prev
    for _, t in ipairs(TABS) do
        local b = Button(frame, t[2], 90, function() tab = t[1] sel = nil frame.scroll:SetVerticalScroll(0) Fill() end)
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 14, -30) end
        frame.tabs[#frame.tabs + 1] = { id = t[1], btn = b }
        prev = b
    end

    frame.head = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.head:SetPoint("TOPLEFT", 18, -64)
    frame.head:SetWidth(520) frame.head:SetJustifyH("LEFT")
    frame.sub = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.sub:SetPoint("TOPLEFT", 18, -84)
    frame.sub:SetWidth(520) frame.sub:SetJustifyH("LEFT")

    frame.scroll = CreateFrame("ScrollFrame", "WrathScroll", frame, "FauxScrollFrameTemplate")
    frame.scroll:SetPoint("TOPLEFT", 14, -106)
    frame.scroll:SetSize(500, ROWS * ROW_H)
    frame.scroll:SetScript("OnVerticalScroll", function(self, offset) FauxScrollFrame_OnVerticalScroll(self, offset, ROW_H, Fill) end)

    frame.rows = {}
    for i = 1, ROWS do
        local r = CreateFrame("Button", nil, frame)
        r:SetSize(500, ROW_H)
        r:SetPoint("TOPLEFT", 14, -106 - (i - 1) * ROW_H)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r.hl = r:CreateTexture(nil, "BACKGROUND")
        r.hl:SetAllPoints() r.hl:SetColorTexture(1, 1, 1, 0.12) r.hl:Hide()
        r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
        local hl = r:GetHighlightTexture()
        if hl then hl:SetVertexColor(1, 1, 1, 0.07) end
        r.dot = r:CreateTexture(nil, "ARTWORK")
        r.dot:SetSize(8, 8) r.dot:SetPoint("LEFT", 4, 0)
        r.dot:SetTexture("Interface\\Buttons\\WHITE8X8")
        r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.name:SetPoint("LEFT", 18, 0)
        r.name:SetWidth(210) r.name:SetJustifyH("LEFT") r.name:SetWordWrap(false)
        r.val = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.val:SetPoint("LEFT", 230, 0)
        r.val:SetWidth(265) r.val:SetJustifyH("LEFT") r.val:SetWordWrap(false)
        r.info = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        r.info:SetPoint("LEFT", r.name, "RIGHT", 4, 0)
        r.info:SetWidth(120) r.info:SetJustifyH("LEFT") r.info:SetWordWrap(false)
        r.score = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.score:SetPoint("LEFT", r.info, "RIGHT", 4, 0)
        r.score:SetWidth(60) r.score:SetJustifyH("CENTER")
        r.ago = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        r.ago:SetPoint("LEFT", r.score, "RIGHT", 4, 0)
        r.ago:SetWidth(70) r.ago:SetJustifyH("RIGHT")
        r:SetScript("OnClick", function(self, b)
            local e = self.entry
            if not e or tab == "log" or tab == "stats" then return end
            local full = N.FullOf(e)
            if b == "RightButton" then
                if e.list then
                    N.ListRemove(full)
                    N.Print(N.Short(full) .. " removed from your hit list.")
                    if sel == N.Key(full) then sel = nil end
                end
            else
                SaveNote()
                sel = N.Key(full)
                frame.noteFor = nil
            end
            Fill()
        end)
        r:SetScript("OnEnter", function(self)
            local e = self.entry
            if not e then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if tab == "stats" then
                if not e.tip then GameTooltip:Hide() return end
                GameTooltip:AddLine(e.label)
                for _, l in ipairs(e.tip) do GameTooltip:AddLine(l, 0.85, 0.85, 0.85) end
            elseif tab == "log" then
                GameTooltip:AddLine(e.kind == "kill" and "Kill" or "Death")
                GameTooltip:AddLine(N.Short(e.who), 1, 1, 1)
                if e.zone and e.zone ~= "" then GameTooltip:AddLine(e.zone, 0.7, 0.7, 0.7) end
                GameTooltip:AddLine(date("%b %d %H:%M", e.t or 0), 0.6, 0.6, 0.6)
                if e.kind == "kill" and e.blow then GameTooltip:AddLine("Killing blow", 0.4, 1, 0.4) end
                if e.revenge then GameTooltip:AddLine("Revenge: they had killed you before", 1, 0.82, 0.25) end
                if e.giant then GameTooltip:AddLine("Giant kill: three or more levels above you", 1, 0.82, 0.25) end
                if e.bully then GameTooltip:AddLine("Bully kill: ten or more levels below you", 1, 0.82, 0.25) end
                if e.ganked then GameTooltip:AddLine(("Ganked: %d enemy players were on you"):format(e.n or 3), 1, 0.5, 0.45) end
                if e.kind == "death" and not e.sure then GameTooltip:AddLine("The game did not name the killer; this enemy was the one on you.", 0.8, 0.8, 0.5, true) end
            else
                N.FillTip(GameTooltip, e)
            end
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        frame.rows[i] = r
    end
    frame.empty = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    frame.empty:SetPoint("TOPLEFT", 22, -118)
    frame.empty:SetWidth(500) frame.empty:SetJustifyH("LEFT")

    -- under the list: add a player, and the selected player's note, priority and remove
    frame.addBox = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    frame.addBox:SetSize(150, 22) frame.addBox:SetAutoFocus(false) frame.addBox:SetMaxLetters(60)
    frame.addBox:SetPoint("BOTTOMLEFT", 22, 52)
    frame.addBox:SetScript("OnEnterPressed", function(self) AddName(self:GetText()) self:SetText("") self:ClearFocus() Fill() end)
    frame.addBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    frame.addBtn = Button(frame, "Add name", 80, function() AddName(frame.addBox:GetText()) frame.addBox:SetText("") frame.addBox:ClearFocus() Fill() end)
    frame.addBtn:SetPoint("LEFT", frame.addBox, "RIGHT", 6, 0)
    frame.targetBtn = Button(frame, "Add target", 90, function() UI.AddTarget() Fill() end)
    frame.targetBtn:SetPoint("LEFT", frame.addBtn, "RIGHT", 4, 0)
    frame.bountyBtn = Button(frame, "Bounties", 70, function() if N.Bounty then N.Bounty.Toggle() end end)
    frame.bountyBtn:SetPoint("LEFT", frame.targetBtn, "RIGHT", 4, 0)
    frame.guildBtn = Button(frame, "Guild lists", 80, function() if N.Extra and N.Extra.OpenView then N.Extra.OpenView() end end)
    frame.guildBtn:SetPoint("LEFT", frame.bountyBtn, "RIGHT", 4, 0)

    frame.noteLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.noteLabel:SetPoint("BOTTOMLEFT", 18, 22) frame.noteLabel:SetText("Note")
    frame.note = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    frame.note:SetSize(270, 22) frame.note:SetAutoFocus(false) frame.note:SetMaxLetters(120)
    frame.note:SetPoint("LEFT", frame.noteLabel, "RIGHT", 10, 0)
    frame.note:SetScript("OnEnterPressed", function(self) SaveNote() self:ClearFocus() end)
    frame.note:SetScript("OnEditFocusLost", function() SaveNote() end)
    frame.note:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    frame.prio = Button(frame, "", 80, function()
        local p = Selected()
        if p then N.CyclePrio(N.FullOf(p)) Fill() end
    end)
    frame.prio:SetPoint("LEFT", frame.note, "RIGHT", 6, 0)
    frame.toggle = Button(frame, "", 90, function()
        local p = Selected()
        if not p then return end
        local full = N.FullOf(p)
        if p.list then
            N.ListRemove(full)
            N.Print(N.Short(full) .. " removed from your hit list.")
            if not N.Get(full) then sel = nil end
        else
            N.ListAdd(full)
            N.Print(N.Short(full) .. " added to your hit list.")
        end
        Fill()
    end)
    frame.toggle:SetPoint("LEFT", frame.prio, "RIGHT", 4, 0)
    frame.bounty = Button(frame, "Bounty", 70, function()
        local p = Selected()
        if p and N.Bounty then N.Bounty.Open(N.Short(N.FullOf(p))) end
    end)
    frame.bounty:SetPoint("LEFT", frame.toggle, "RIGHT", 4, 0)

    frame:SetScript("OnUpdate", function(self, dt)
        self.t = (self.t or 0) + dt
        if self.t > 1 then self.t = 0 Fill() end
    end)
    frame:SetScript("OnShow", Fill)
    frame:Hide()
end

function UI.Refresh() Fill() end
function UI.Toggle()
    Build()
    frame:SetShown(not frame:IsShown())
    Fill()
end
N.AddHook("listChanged", function() Fill() end)
N.AddHook("recorded", function() Fill() end)

---------------------------------------------------------------------------
-- Details shown in the window's rows and on the tooltip of players you point at
---------------------------------------------------------------------------
function N.FillTip(tt, p)
    local pr = N.PRIO[p.prio or 2]
    tt:AddLine(("|cff%s%s|r"):format(N.ClassColor(p.class), N.Short(N.FullOf(p))))
    local bits = {}
    if p.level and p.level > 0 then bits[#bits + 1] = "Level " .. p.level elseif p.level == -1 then bits[#bits + 1] = "Level ??" end
    if p.race then bits[#bits + 1] = p.race end
    if p.class then bits[#bits + 1] = N.ClassName(p.class) end
    if #bits > 0 then tt:AddLine(table.concat(bits, " "), 0.85, 0.85, 0.85) end
    if p.guild then tt:AddLine("<" .. p.guild .. ">", 0.6, 0.9, 0.6) end
    if p.list then tt:AddLine("On your hit list, " .. pr[1] .. " priority" .. (p.auto and " (added automatically)" or ""), 1, 0.4, 0.35) end
    tt:AddDoubleLine("You killed them", tostring(p.k or 0) .. ((p.kb or 0) > 0 and ("  (" .. p.kb .. " killing blows)") or ""), 0.8, 0.8, 0.8, 0.4, 1, 0.4)
    local dg = (p.dg or 0) > 0 and ("  (" .. p.dg .. " likely)") or ""
    tt:AddDoubleLine("They killed you", tostring((p.d or 0) + (p.dg or 0)) .. dg, 0.8, 0.8, 0.8, 1, 0.4, 0.4)
    if p.last then tt:AddDoubleLine("Last seen", N.Ago(p.last) .. ((p.zone and p.zone ~= "") and (", " .. p.zone) or ""), 0.8, 0.8, 0.8, 0.9, 0.9, 0.9) end
    if p.lastKill then tt:AddDoubleLine("You last killed them", N.Ago(p.lastKill), 0.8, 0.8, 0.8, 0.9, 0.9, 0.9) end
    if p.lastDeath then tt:AddDoubleLine("They last killed you", N.Ago(p.lastDeath), 0.8, 0.8, 0.8, 0.9, 0.9, 0.9) end
    if p.note then tt:AddLine(p.note, 1, 0.9, 0.5, true) end
end

local function UnitTip(tt)
    if not (N.db and N.db.tooltip) then return end
    if tt ~= GameTooltip then return end
    local unit = "mouseover"
    local ok, _, u = pcall(tt.GetUnit, tt)
    if ok and type(u) == "string" and not N.IsSecret(u) then unit = u end
    if not UnitExists(unit) or not UnitIsPlayer(unit) then return end
    local full = N.UnitFull(unit)
    if not full then return end
    local p = N.Get(full)
    if not p or not (p.list or (p.k or 0) + (p.d or 0) + (p.dg or 0) > 0) then return end
    tt:AddLine(" ")
    tt:AddLine("|cffd9534fWrath|r")
    N.FillTip(tt, p)
    tt:Show()
end
N.AddHook("loaded", function()
    local done = false
    if _G.TooltipDataProcessor and _G.TooltipDataProcessor.AddTooltipPostCall and _G.Enum and _G.Enum.TooltipDataType then
        done = pcall(_G.TooltipDataProcessor.AddTooltipPostCall, _G.Enum.TooltipDataType.Unit, function(tt)
            local ok, err = pcall(UnitTip, tt)
            if not ok then N.ReportError("Wrath (tooltip)", err) end
        end)
    end
    if not done and GameTooltip and GameTooltip.HookScript then
        pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", function(tt)
            local ok, err = pcall(UnitTip, tt)
            if not ok then N.ReportError("Wrath (tooltip)", err) end
        end)
    end
end)

---------------------------------------------------------------------------
-- Minimap button: left window, right alerts on or off, Alt-click options and looks, Shift-click add your target
---------------------------------------------------------------------------
local btn
local function Place(angle)
    local a = math.rad(angle or N.db.minimap.angle or 200)
    local r = (Minimap:GetWidth() / 2) + 5
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end
local function DragUpdate()
    local mx, my = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    local atan2 = math.atan2 or atan2
    local angle = math.deg(atan2(cy / scale - my, cx / scale - mx)) % 360
    N.db.minimap.angle = angle
    Place(angle)
end
local function MakeMinimap()
    if btn or not Minimap or not N.db.minimap.show then return end
    btn = CreateFrame("Button", "WrathMinimapButton", Minimap)
    btn:SetSize(31, 31)
    btn:SetFrameStrata("HIGH")
    btn:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 8)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(22, 22) bg:SetPoint("CENTER")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20) icon:SetPoint("CENTER")
    icon:SetTexture("Interface\\AddOns\\Wrath\\Media\\Icon")
    icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(52, 52) border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
    btn:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", DragUpdate) end)
    btn:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    btn:SetScript("OnClick", function(_, b)
        GameTooltip:Hide()
        if IsAltKeyDown and IsAltKeyDown() and N.WinLook then N.WinLook.Toggle() return end
        if IsControlKeyDown and IsControlKeyDown() and N.Bounty then N.Bounty.Toggle() return end
        if IsShiftKeyDown and IsShiftKeyDown() then UI.AddTarget() Fill() return end
        if b == "RightButton" then
            N.db.alerts = not N.db.alerts
            N.Print("Alerts " .. (N.db.alerts and "on." or "off."))
        else
            UI.Toggle()
        end
    end)
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        local s = N.Store()
        local n = 0
        if s then for _, p in pairs(s.players) do if p.list then n = n + 1 end end end
        GameTooltip:AddLine("|cffd9534fWrath|r  " .. n .. " on the hit list")
        local nem = N.Nemesis()
        if nem then GameTooltip:AddLine(("Archnemesis: %s (%d)"):format(N.Short(N.FullOf(nem)), N.Deaths(nem)), 1, 0.5, 0.45) end
        GameTooltip:AddLine("Left-click: window", 0.9, 0.9, 0.9)
        GameTooltip:AddLine("Right-click: alerts " .. (N.db.alerts and "off" or "on"), 0.9, 0.9, 0.9)
        GameTooltip:AddLine("Alt-click: options and looks", 0.9, 0.9, 0.9)
        GameTooltip:AddLine("Shift-click: add your target", 0.9, 0.9, 0.9)
        GameTooltip:AddLine("Ctrl-click: bounty board", 0.9, 0.9, 0.9)
        GameTooltip:AddLine("Drag: move this button", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Place()
end
function UI.UpdateMinimap()
    if N.db.minimap.show then
        MakeMinimap()
        if btn then btn:Show() end
    elseif btn then
        btn:Hide()
    end
end
N.AddHook("loaded", function() N.On("PLAYER_LOGIN", MakeMinimap) end)

function Wrath_OnAddonCompartmentClick() UI.Toggle() end
function Wrath_Toggle() UI.Toggle() end
