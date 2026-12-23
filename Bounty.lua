-- Wrath: bounty board. Post a gold reward on an enemy player, let a guildmate who also runs Wrath claim it, and get a record
-- of the kill as proof. Wrath cannot hold or move gold: you pay the hunter yourself (trade). A hunter who is not paid can report
-- the poster, and the report is passed to every guildmate who runs Wrath, so a poster who does not pay is known.
local ADDON_NAME, N = ...
local Bn = {}
N.Bounty = Bn

local PREFIX = "WRATHB"
local MAX_POSTS, MAX_GOLD, MAX_HOURS = 5, 50000, 72
local BAD_REPORTS = 2          -- different hunters who reported a poster before the board warns about them

N.DEFAULTS.bountyHideBad = true  -- hide bounties from posters who have not paid several hunters

pcall(function() if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end end)

local function Now() return (GetServerTime and GetServerTime()) or time() end
local function Me()
    local a, b = UnitName("player")
    return N.JoinName and N.JoinName(a, b) or a
end
local function MeFirst() return UnitName("player") end
local function Send(msg, to)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    if to then pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, "WHISPER", to)
    elseif IsInGuild and IsInGuild() then pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, "GUILD") end
end

-- everything lives on the character store: s.bounty = { board = {[id]=b}, ledger = {[poster key] = {name=, rep = {[hunter]=n}, paid=n}} }
local function Data()
    local s = N.Store()
    if not s then return nil end
    s.bounty = s.bounty or {}
    local d = s.bounty
    d.board, d.ledger = d.board or {}, d.ledger or {}
    return d
end

local function Prune(d)
    local t = Now()
    for id, b in pairs(d.board) do
        if b.exp and t > b.exp + 3600 then d.board[id] = nil end
    end
end

local function Bad(d, poster)
    local l = d.ledger[N.Key(poster)]
    if not l then return 0 end
    local n = 0 for _ in pairs(l.rep or {}) do n = n + 1 end
    return n
end

local function Posted(d)
    local n, me = 0, N.Key(Me())
    for _, b in pairs(d.board) do
        if N.Key(b.poster) == me and (b.state == "open" or b.state == "claimed" or b.state == "proof") then n = n + 1 end
    end
    return n
end

---------------------------------------------------------------------------
-- Posting and acting on bounties
---------------------------------------------------------------------------
function Bn.Post(target, gold, hours)
    local d = Data()
    if not d then return false, "Not ready yet." end
    target = N.Typed and N.Typed(target) or target
    gold, hours = tonumber(gold), tonumber(hours) or 24
    if not target or target == "" then return false, "Type the player's name." end
    if not gold or gold < 1 or gold > MAX_GOLD then return false, ("The reward must be between 1 and %d gold."):format(MAX_GOLD) end
    hours = math.max(1, math.min(MAX_HOURS, math.floor(hours)))
    if not (IsInGuild and IsInGuild()) then return false, "You need to be in a guild to share a bounty." end
    if Posted(d) >= MAX_POSTS then return false, ("You can have %d bounties out at a time."):format(MAX_POSTS) end
    if N.Key(target) == N.Key(Me()) or N.Key(target) == N.Key(MeFirst()) then return false, "You cannot put a bounty on yourself." end
    local id = ("%s%d"):format(MeFirst():sub(1, 3):upper(), Now() % 1000000)
    local b = { id = id, poster = Me(), target = target, gold = math.floor(gold), exp = Now() + hours * 3600, state = "open", t = Now() }
    d.board[id] = b
    Send(table.concat({ "B", id, b.poster, b.target, b.gold, b.exp, "open", "" }, "|"))
    N.Print(("Bounty posted: %d gold on %s for %d hours. Pay the hunter yourself once Wrath shows the proof."):format(b.gold, target, hours))
    return true
end

function Bn.Cancel(id)
    local d = Data() local b = d and d.board[id]
    if not (b and N.Key(b.poster) == N.Key(Me())) then return end
    b.state = "cancelled"
    Send("X|" .. id)
end

function Bn.Claim(id)
    local d = Data() local b = d and d.board[id]
    if not b or b.state ~= "open" then return end
    if N.Key(b.poster) == N.Key(Me()) then return end
    b.pending = Now()
    Send("C|" .. id .. "|" .. Me(), nil)
    N.Print("Claim sent. The poster must be online to confirm it.")
end

function Bn.Paid(id)
    local d = Data() local b = d and d.board[id]
    if not (b and N.Key(b.poster) == N.Key(Me()) and b.state == "proof") then return end
    b.state = "paid"
    Send("D|" .. id)
end

-- the hunter says the poster did not pay
function Bn.Report(id)
    local d = Data() local b = d and d.board[id]
    if not (b and b.state == "proof" and b.hunter and N.Key(b.hunter) == N.Key(Me())) then return end
    b.state = "unpaid"
    Send(table.concat({ "N", id, b.poster, Me() }, "|"))
    local l = d.ledger[N.Key(b.poster)] or { name = b.poster, rep = {} }
    d.ledger[N.Key(b.poster)] = l
    l.name = b.poster
    l.rep[N.Key(Me())] = (l.rep[N.Key(Me())] or 0) + 1
    N.Print(("%s has been reported to your guild for not paying."):format(N.Short(b.poster)))
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
local function Upsert(d, id, poster, target, gold, exp, state, hunter)
    if #id > 24 or #poster > 60 or #target > 60 then return end
    local b = d.board[id]
    if b and N.Key(b.poster) ~= N.Key(poster) then return end
    if not b then
        local n = 0 for _ in pairs(d.board) do n = n + 1 end
        if n > 300 then return end
        b = { id = id, poster = poster, target = target, t = Now() }
        d.board[id] = b
    end
    b.gold, b.exp = tonumber(gold) or b.gold or 0, tonumber(exp) or b.exp or 0
    if b.gold > MAX_GOLD or b.gold < 1 then d.board[id] = nil return end
    if state and state ~= "" then b.state = state end
    if hunter and hunter ~= "" then b.hunter = hunter end
end

local function Handle(text, channel, sender)
    local d = Data()
    if not d then return end
    local tag, a, b2, c, e, f, g, h = strsplit("|", text)
    local mine = N.Key(Me())
    if tag == "B" then
        Upsert(d, a, b2, c, e, f, g, h)
    elseif tag == "Q" then
        for _, b in pairs(d.board) do
            if N.Key(b.poster) == mine and b.state ~= "cancelled" then
                Send(table.concat({ "B", b.id, b.poster, b.target, b.gold, b.exp, b.state, b.hunter or "" }, "|"), sender)
            end
        end
    elseif tag == "X" then
        local b = d.board[a]
        local first = sender:match("^[^%-]+")
        if b and first and N.Key(b.poster:match("^%S+")) == N.Key(first) then b.state = "cancelled" end
    elseif tag == "C" then
        local b = d.board[a]
        if b and N.Key(b.poster) == mine and b.state == "open" and b.exp > Now() then
            b.state, b.hunter, b.claimT = "claimed", b2, Now()
            Send(table.concat({ "B", b.id, b.poster, b.target, b.gold, b.exp, b.state, b.hunter }, "|"))
            N.Print(("%s claimed your bounty on %s."):format(N.Short(b2), b.target))
        end
    elseif tag == "K" then
        -- proof of kill from the hunter: a, kill time b2, zone c, killing blow e, level f
        local b = d.board[a]
        if b and N.Key(b.poster) == mine and b.state == "claimed" and b.hunter then
            local t = tonumber(b2) or 0
            if t >= (b.claimT or 0) - 5 and t <= b.exp + 60 and t <= Now() + 60 then
                b.state = "proof"
                b.proof = { t = t, zone = c, blow = e == "1", level = tonumber(f) }
                Send(table.concat({ "V", b.id, t, c or "", e or "0", f or "" }, "|"))
                N.Print(("|cff40ff40Proof of kill:|r %s killed %s (%s, %s). Pay them %d gold, then press Mark paid."):format(
                    N.Short(b.hunter), b.target, c or "?", N.Ago and N.Ago(t) or "just now", b.gold))
            end
        end
    elseif tag == "V" then
        local b = d.board[a]
        local first = sender:match("^[^%-]+")
        if b and first and N.Key(b.poster:match("^%S+")) == N.Key(first) then
            b.state = "proof"
            b.proof = { t = tonumber(b2), zone = c, blow = e == "1", level = tonumber(f) }
        end
    elseif tag == "D" then
        local b = d.board[a]
        local first = sender:match("^[^%-]+")
        if b and first and N.Key(b.poster:match("^%S+")) == N.Key(first) then b.state = "paid" end
    elseif tag == "N" then
        -- someone reports a poster who did not pay: a = id, b2 = poster, c = hunter
        if type(b2) == "string" and type(c) == "string" and #b2 <= 60 and #c <= 60 then
            local l = d.ledger[N.Key(b2)] or { name = b2, rep = {} }
            d.ledger[N.Key(b2)] = l
            l.rep[N.Key(c)] = (l.rep[N.Key(c)] or 0) + 1
            local b = d.board[a]
            if b then b.state = "unpaid" end
        end
    end
end

N.On("CHAT_MSG_ADDON", function(_, prefix, text, channel, sender)
    if prefix ~= PREFIX or type(text) ~= "string" or N.IsSecret(text) or type(sender) ~= "string" then return end
    if sender:match("^[^%-]+") == MeFirst() then return end
    local ok, err = pcall(Handle, text, channel, sender)
    if not ok then N.ReportError("Wrath (bounty)", err) end
end)

-- proof of kill: when you kill a claimed target, tell the poster
N.AddHook("loaded", function()
    N.AddHook("recorded", function(kind, p, entry)
        if kind ~= "kill" then return end
        local d = Data()
        if not d then return end
        local who = N.Key(N.FullOf(p))
        local short = N.Key(p.name)
        for _, b in pairs(d.board) do
            if b.state == "claimed" and b.hunter and N.Key(b.hunter) == N.Key(Me()) and b.exp > Now() then
                local tk = N.Key(b.target)
                if tk == who or tk == short then
                    Send(table.concat({ "K", b.id, Now(), N.Zone() or "", entry and entry.blow and "1" or "0", p.level or "" }, "|"))
                    N.Print(("Proof of your kill on %s was sent to %s."):format(b.target, N.Short(b.poster)))
                end
            end
        end
    end)
end)

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local frame, sel
local ROWS, ROW_H = 9, 24
local STATE = { open = "|cffffd140open|r", claimed = "|cff9acdffclaimed|r", proof = "|cff40ff40proof|r", paid = "|cff808080paid|r",
    unpaid = "|cffff5050not paid|r", cancelled = "|cff808080cancelled|r" }

local function List()
    local d = Data()
    local out = {}
    if not d then return out end
    Prune(d)
    local hide = N.db and N.db.bountyHideBad
    for _, b in pairs(d.board) do
        if b.state ~= "cancelled" and not (hide and Bad(d, b.poster) >= BAD_REPORTS and N.Key(b.poster) ~= N.Key(Me())) then out[#out + 1] = b end
    end
    table.sort(out, function(x, y) return (x.t or 0) > (y.t or 0) end)
    return out
end

local function Fill()
    if not frame then return end
    local d = Data()
    local list = List()
    local me = N.Key(Me())
    for i = 1, ROWS do
        local r, b = frame.rows[i], list[i]
        if b then
            r.b = b
            local bad = Bad(d, b.poster)
            local left = b.exp - Now()
            r.text:SetText(("%s  |cffffd140%dg|r  %s  |cff8a8f98by %s%s%s|r"):format(STATE[b.state] or b.state, b.gold, b.target, N.Short(b.poster),
                bad > 0 and (" |cffff5050(" .. bad .. " unpaid reports)|r") or "",
                (b.state == "open" or b.state == "claimed") and left > 0 and ("  " .. math.ceil(left / 3600) .. "h left") or ""))
            r.hl:SetShown(sel == b.id)
            r:Show()
        else r.b = nil r:Hide() end
    end
    local b = sel and d and d.board[sel]
    local mineP = b and N.Key(b.poster) == me
    local mineH = b and b.hunter and N.Key(b.hunter) == me
    frame.claim:SetEnabled(b and b.state == "open" and not mineP and b.exp > Now() and true or false)
    frame.cancel:SetEnabled(mineP and (b.state == "open" or b.state == "claimed") and true or false)
    frame.paid:SetEnabled(mineP and b.state == "proof" and true or false)
    frame.report:SetEnabled(mineH and b.state == "proof" and true or false)
    if b and b.proof then
        frame.detail:SetText(("Proof: %s killed %s in %s%s, %s."):format(N.Short(b.hunter or "?"), b.target, b.proof.zone or "?",
            b.proof.blow and " (killing blow)" or "", N.Ago and N.Ago(b.proof.t) or ""))
    elseif b then
        frame.detail:SetText(b.hunter and ("Claimed by %s."):format(N.Short(b.hunter)) or "Nobody has claimed this yet.")
    else frame.detail:SetText("Pick a bounty to claim it, or post your own below.") end
end

local function Build()
    if frame then return end
    frame = N.WinLook.NewWindow("WrathBountyFrame")
    N.WinLook.Attach("bounty", frame)
    frame:SetFrameStrata("DIALOG") frame:SetToplevel(true) frame:SetSize(560, 420) frame:SetPoint("CENTER", 0, 40)
    frame:SetMovable(true) frame:EnableMouse(true) frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving) frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetClampedToScreen(true)
    if frame.TitleText then frame.TitleText:SetText("|cffd9534fWrath|r  bounty board") end
    if UISpecialFrames then table.insert(UISpecialFrames, "WrathBountyFrame") end
    local function Btn(text, w, fn)
        local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        b:SetSize(w, 22) b:SetText(text) b:SetScript("OnClick", fn)
        return b
    end
    frame.rows = {}
    for i = 1, ROWS do
        local r = CreateFrame("Button", nil, frame)
        r:SetSize(530, ROW_H) r:SetPoint("TOPLEFT", 14, -34 - (i - 1) * ROW_H)
        r.hl = r:CreateTexture(nil, "BACKGROUND") r.hl:SetAllPoints() r.hl:SetColorTexture(1, 1, 1, 0.12) r.hl:Hide()
        r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
        local h = r:GetHighlightTexture() if h then h:SetVertexColor(1, 1, 1, 0.07) end
        r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.text:SetPoint("LEFT", 6, 0) r.text:SetWidth(520) r.text:SetJustifyH("LEFT") r.text:SetWordWrap(false)
        r:SetScript("OnClick", function(self) sel = self.b and self.b.id Fill() end)
        frame.rows[i] = r
    end
    frame.detail = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.detail:SetPoint("TOPLEFT", 18, -34 - ROWS * ROW_H - 6) frame.detail:SetWidth(520) frame.detail:SetJustifyH("LEFT")
    local y = -34 - ROWS * ROW_H - 30
    frame.claim = Btn("Claim", 90, function() if sel then Bn.Claim(sel) Fill() end end)
    frame.claim:SetPoint("TOPLEFT", 14, y)
    frame.cancel = Btn("Cancel mine", 100, function() if sel then Bn.Cancel(sel) Fill() end end)
    frame.cancel:SetPoint("LEFT", frame.claim, "RIGHT", 4, 0)
    frame.paid = Btn("Mark paid", 90, function() if sel then Bn.Paid(sel) Fill() end end)
    frame.paid:SetPoint("LEFT", frame.cancel, "RIGHT", 4, 0)
    frame.report = Btn("Report: not paid", 130, function() if sel then Bn.Report(sel) Fill() end end)
    frame.report:SetPoint("LEFT", frame.paid, "RIGHT", 4, 0)
    local rf = Btn("Refresh", 80, function() Bn.Refresh() end)
    rf:SetPoint("LEFT", frame.report, "RIGHT", 4, 0)

    local lab = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lab:SetPoint("TOPLEFT", 18, y - 36) lab:SetText("Post a bounty:   player          gold          hours")
    local function Box(w, x, text)
        local e = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
        e:SetSize(w, 22) e:SetPoint("TOPLEFT", x, y - 52) e:SetAutoFocus(false) e:SetText(text or "")
        e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        return e
    end
    frame.who = Box(160, 22, "")
    frame.gold = Box(70, 192, "")
    frame.hrs = Box(50, 272, "24")
    local post = Btn("Post", 80, function()
        local ok, msg = Bn.Post(frame.who:GetText(), frame.gold:GetText(), frame.hrs:GetText())
        if ok then frame.who:SetText("") frame.gold:SetText("") Fill() else N.Print(msg) end
    end)
    post:SetPoint("LEFT", frame.hrs, "RIGHT", 10, 0)
    local tb = Btn("Use my target", 110, function()
        local f = N.UnitFull and N.UnitFull("target")
        if f then frame.who:SetText(N.Short(f)) end
    end)
    tb:SetPoint("LEFT", post, "RIGHT", 4, 0)
    local note = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("BOTTOMLEFT", 18, 12) note:SetWidth(520) note:SetJustifyH("LEFT")
    note:SetText("Wrath cannot hold gold. When proof of a kill shows, pay the hunter yourself. A hunter who is not paid can report you, and guildmates see the report.")
    frame:Hide()
end

function Bn.Refresh()
    Send("Q")
    if frame then Fill() end
end

-- open the board with a player's name ready to post (from the player list)
function Bn.Open(name)
    Build()
    frame:Show()
    frame.who:SetText(name or "")
    frame.gold:SetFocus()
    Bn.Refresh()
    Fill()
end

function Bn.Toggle()
    Build()
    if frame:IsShown() then frame:Hide() return end
    frame:Show()
    Bn.Refresh()
    Fill()
end

local tick = CreateFrame("Frame")
local acc = 0
tick:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc > 2 then acc = 0 if frame and frame:IsShown() then Fill() end end
end)
